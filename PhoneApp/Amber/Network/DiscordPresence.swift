import Foundation
import Observation

@MainActor
@Observable
final class DiscordSession {
  static let shared = DiscordSession()
  private static let enabledKey = "discord.enabled"
  private static let nameKey = "discord.username"
  private static let swapKey = "discord.swap"
  private static let service = "app.amber.Amber.discord"

  var enabled: Bool {
    didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
  }
  var swapTitle: Bool {
    didSet { UserDefaults.standard.set(swapTitle, forKey: Self.swapKey) }
  }
  private(set) var username: String?

  private init() {
    enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
    swapTitle = UserDefaults.standard.bool(forKey: Self.swapKey)
    username = UserDefaults.standard.string(forKey: Self.nameKey)
  }

  var token: String? { SecretStore.read(service: Self.service, account: "token") }
  var signedIn: Bool { token != nil }

  func signIn(token: String) async -> Bool {
    guard let url = URL(string: "https://discord.com/api/v9/users/@me") else { return false }
    var request = URLRequest(url: url)
    request.setValue(token, forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 20
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse)?.statusCode == 200,
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let name = object["username"] as? String
    else { return false }
    SecretStore.write(token, service: Self.service, account: "token")
    UserDefaults.standard.set(name, forKey: Self.nameKey)
    username = name
    enabled = true
    return true
  }

  func signOut() {
    SecretStore.write(nil, service: Self.service, account: "token")
    UserDefaults.standard.removeObject(forKey: Self.nameKey)
    username = nil
    enabled = false
  }
}

@MainActor
final class DiscordGateway: NSObject {
  static let shared = DiscordGateway()
  private static let applicationID = "1411019391843172514"
  private static let fatalCloseCodes: Set<Int> = [4004, 4010, 4011, 4012, 4013, 4014]

  private var session: URLSession?
  private var task: URLSessionWebSocketTask?
  private var heartbeat: Task<Void, Never>?
  private var reconnect: Task<Void, Never>?
  private var seq: Int?
  private var token: String?
  private var ready = false
  private var awaitingAck = false
  private var lastPresence: String?
  private var failures = 0
  private var generation = 0

  var isConnected: Bool { token != nil }

  func connect(token: String) {
    disconnect()
    self.token = token
    failures = 0
    open()
  }

  func disconnect() {
    token = nil
    lastPresence = nil
    tearDown()
  }

  func update(title: String, artist: String, album: String?, position: Double, duration: Double, speed: Float, swap: Bool) {
    guard token != nil else { return }
    let payload = Self.presence(
      title: title, artist: artist, album: album, position: position, duration: duration,
      speed: speed, swap: swap)
    lastPresence = payload
    if ready { send(payload) }
  }

  func clear() {
    guard token != nil else { return }
    let payload = #"{"op":3,"d":{"since":null,"status":"online","afk":false,"activities":[]}}"#
    lastPresence = payload
    if ready { send(payload) }
  }

  private static func json(_ object: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object),
      let text = String(data: data, encoding: .utf8)
    else { return "{}" }
    return text
  }

  private static func presence(
    title: String, artist: String, album: String?, position: Double, duration: Double,
    speed: Float, swap: Bool
  ) -> String {
    let rate = speed <= 0.01 ? 1.0 : Double(speed)
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    let start = now - Int64(position * 1000 / rate)
    let end = duration > 0 ? start + Int64(duration * 1000 / rate) : start + 1
    let details = swap ? artist : title
    let state = swap ? title : artist
    var activity: [String: Any] = [
      "name": "Amber", "type": 2,
      "details": rate == 1 ? details : details + " [\(rate)x]",
      "state": state,
      "timestamps": ["start": start, "end": end],
    ]
    if let album, !album.isEmpty { activity["assets"] = ["large_text": album] }
    activity["application_id"] = applicationID
    return json(["op": 3, "d": ["since": now, "status": "online", "afk": false, "activities": [activity]]])
  }

  private func open() {
    tearDown()
    guard token != nil, let url = URL(string: "wss://gateway.discord.gg/?v=9&encoding=json") else { return }
    generation += 1
    let session = URLSession(configuration: .default)
    let socket = session.webSocketTask(with: url)
    self.session = session
    task = socket
    socket.resume()
    listen(generation, socket)
  }

  private func tearDown() {
    heartbeat?.cancel()
    heartbeat = nil
    reconnect?.cancel()
    reconnect = nil
    ready = false
    awaitingAck = false
    seq = nil
    task?.cancel(with: .goingAway, reason: nil)
    task = nil
    session?.finishTasksAndInvalidate()
    session = nil
  }

  private func scheduleReconnect(closeCode: Int? = nil) {
    if let closeCode, Self.fatalCloseCodes.contains(closeCode) {
      disconnect()
      return
    }
    guard token != nil, reconnect == nil else { return }
    tearDown()
    failures += 1
    let delay = min(60.0, pow(2.0, Double(min(failures, 6))))
    reconnect = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, let self else { return }
      self.reconnect = nil
      self.open()
    }
  }

  private func listen(_ generation: Int, _ socket: URLSessionWebSocketTask) {
    Task { [weak self] in
      while true {
        do {
          let message = try await socket.receive()
          guard let self, generation == self.generation else { return }
          if case .string(let text) = message { self.handle(text) }
        } catch {
          guard let self, generation == self.generation else { return }
          self.scheduleReconnect(closeCode: socket.closeCode.rawValue == 0 ? nil : socket.closeCode.rawValue)
          return
        }
      }
    }
  }

  private func handle(_ text: String) {
    guard let data = text.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return }
    if let value = object["s"] as? Int { seq = value }
    switch object["op"] as? Int {
    case 10:
      guard let payload = object["d"] as? [String: Any],
        let interval = payload["heartbeat_interval"] as? Double, let token
      else { return }
      startHeartbeat(interval / 1000)
      send(
        Self.json([
          "op": 2,
          "d": [
            "token": token,
            "properties": ["os": "iOS", "browser": "Discord Client", "device": ""],
            "compress": false, "intents": 0,
          ] as [String: Any],
        ]))
    case 0 where object["t"] as? String == "READY":
      ready = true
      failures = 0
      if let lastPresence { send(lastPresence) }
    case 1:
      beat()
    case 11:
      awaitingAck = false
    case 7, 9:
      scheduleReconnect()
    default:
      break
    }
  }

  private func startHeartbeat(_ seconds: Double) {
    heartbeat?.cancel()
    awaitingAck = false
    heartbeat = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(max(5, seconds)))
        guard !Task.isCancelled, let self else { return }
        if self.awaitingAck {
          self.scheduleReconnect()
          return
        }
        self.beat()
      }
    }
  }

  private func beat() {
    awaitingAck = true
    send(Self.json(["op": 1, "d": seq ?? 0] as [String: Any]))
  }

  private func send(_ text: String) {
    guard let task else { return }
    Task { try? await task.send(.string(text)) }
  }
}

@MainActor
final class DiscordPresenceController {
  private var signature = ""
  private var lastStart = 0.0

  func run(player: PlayerModel) async {
    while !Task.isCancelled {
      refresh(player: player)
      try? await Task.sleep(for: .seconds(1))
    }
  }

  private func refresh(player: PlayerModel) {
    let session = DiscordSession.shared
    let gateway = DiscordGateway.shared
    guard session.enabled, let token = session.token else {
      if gateway.isConnected { gateway.disconnect() }
      signature = ""
      return
    }
    if !gateway.isConnected { gateway.connect(token: token) }
    guard let song = player.current, player.isPlaying else {
      if signature != "idle" {
        signature = "idle"
        gateway.clear()
      }
      return
    }
    let elapsed = min(Date.now.timeIntervalSince(player.positionSampledAt), 1.5)
    let position = player.position + elapsed
    let start = Date().timeIntervalSince1970 - position / Double(max(player.speed, 0.1))
    let next = song.id + "|" + String(session.swapTitle) + "|" + String(player.speed)
    if next == signature, abs(start - lastStart) < 3 { return }
    signature = next
    lastStart = start
    gateway.update(
      title: song.title, artist: song.artist, album: song.albumName, position: position,
      duration: player.duration, speed: player.speed, swap: session.swapTitle)
  }
}
