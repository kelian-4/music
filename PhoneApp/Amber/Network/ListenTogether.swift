import UIKit
import Foundation
import Observation

struct PartyTrack: Hashable, Sendable {
  var videoId: String
  var title: String
  var artist: String
  var thumbnailURL: String?
  var durationMs: Int64?
  var fromAutoplay = false

  init(videoId: String, title: String, artist: String, thumbnailURL: String? = nil, durationMs: Int64? = nil) {
    self.videoId = videoId
    self.title = title
    self.artist = artist
    self.thumbnailURL = thumbnailURL
    self.durationMs = durationMs
  }

  init?(_ json: [String: Any]) {
    guard let id = json["videoId"] as? String, !id.isEmpty else { return nil }
    videoId = id
    title = json["title"] as? String ?? ""
    artist = json["artist"] as? String ?? ""
    thumbnailURL = json["thumbnailUrl"] as? String
    durationMs = (json["durationMs"] as? NSNumber)?.int64Value
    fromAutoplay = json["fromAutoplay"] as? Bool ?? false
  }

  var json: [String: Any] {
    var result: [String: Any] = ["videoId": videoId, "title": title, "artist": artist, "fromAutoplay": fromAutoplay]
    if let thumbnailURL { result["thumbnailUrl"] = thumbnailURL }
    if let durationMs { result["durationMs"] = durationMs }
    return result
  }
}

struct PartyMember: Identifiable, Hashable, Sendable {
  var memberId: String
  var displayName: String
  var isHost: Bool
  var connected: Bool
  var id: String { memberId }
  var name: String { displayName.isEmpty ? String(memberId.prefix(6)).uppercased() : displayName }

  init?(_ json: [String: Any]) {
    guard let id = json["memberId"] as? String else { return nil }
    memberId = id
    displayName = json["displayName"] as? String ?? ""
    isHost = json["isHost"] as? Bool ?? false
    connected = json["connected"] as? Bool ?? false
  }
}

struct PartyPlayback: Sendable {
  var seq: Int64 = 0
  var track: PartyTrack?
  var queueSeq: Int64 = 0
  var isPlaying = false
  var positionMs: Int64 = 0
  var anchorMs: Int64 = 0

  init() {}

  init(_ json: [String: Any]) {
    seq = (json["seq"] as? NSNumber)?.int64Value ?? 0
    track = (json["track"] as? [String: Any]).flatMap(PartyTrack.init)
    queueSeq = (json["queueSeq"] as? NSNumber)?.int64Value ?? 0
    isPlaying = json["isPlaying"] as? Bool ?? false
    positionMs = (json["positionMs"] as? NSNumber)?.int64Value ?? 0
    anchorMs = (json["anchorMs"] as? NSNumber)?.int64Value ?? 0
  }
}

struct PartyMembership: Sendable {
  var code: String
  var token: String
  var you: PartyMember
  var members: [PartyMember]
  var playback: PartyPlayback
  var maxMembers: Int
  var hostOnlyControl: Bool
}

enum PartyAPI {
  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  static func normalize(_ raw: String) -> String {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty { return "" }
    if !text.contains("://") { text = "https://" + text }
    while text.hasSuffix("/") { text.removeLast() }
    return text
  }

  private static func send(
    _ base: String, _ path: String, method: String, body: [String: Any]? = nil, token: String? = nil
  ) async throws -> [String: Any] {
    guard let url = URL(string: base + path) else { throw Failure(message: "That does not look like a server address.") }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.timeoutInterval = 20
    if let body {
      request.httpBody = try JSONSerialization.data(withJSONObject: body)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await URLSession.shared.data(for: request)
    } catch {
      throw Failure(message: "The Listen Together server could not be reached.")
    }
    let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
      let message = object["message"] as? String ?? ""
      let code = object["error"] as? String ?? ""
      throw Failure(message: message.isEmpty ? (code.isEmpty ? "The server answered \(status)." : code) : message)
    }
    return object
  }

  static func probe(_ base: String) async -> Bool {
    guard let url = URL(string: base + "/healthz") else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 8
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse)?.statusCode == 200
    else { return false }
    return String(decoding: data, as: UTF8.self).contains("\"ok\":true")
  }

  private static func membership(_ json: [String: Any]) throws -> PartyMembership {
    guard let code = json["code"] as? String, let token = json["token"] as? String,
      let you = (json["you"] as? [String: Any]).flatMap(PartyMember.init),
      let party = json["party"] as? [String: Any]
    else { throw Failure(message: "The server sent an unexpected answer.") }
    return PartyMembership(
      code: code, token: token, you: you,
      members: (party["members"] as? [[String: Any]] ?? []).compactMap(PartyMember.init),
      playback: PartyPlayback(party["playback"] as? [String: Any] ?? [:]),
      maxMembers: (party["maxMembers"] as? NSNumber)?.intValue ?? 5,
      hostOnlyControl: party["hostOnlyControl"] as? Bool ?? false)
  }

  static func create(base: String, userId: String, deviceId: String, name: String) async throws -> PartyMembership {
    let body: [String: Any] = ["userId": userId, "deviceId": deviceId, "displayName": name]
    return try membership(try await send(base, "/api/parties", method: "POST", body: body))
  }

  static func join(base: String, code: String, userId: String, deviceId: String, name: String) async throws -> PartyMembership {
    let body: [String: Any] = ["userId": userId, "deviceId": deviceId, "displayName": name]
    return try membership(try await send(base, "/api/parties/\(code)/join", method: "POST", body: body))
  }

  static func leave(base: String, code: String, token: String) async {
    _ = try? await send(base, "/api/parties/\(code)/leave", method: "POST", token: token)
  }
}

@MainActor
@Observable
final class ListenTogether {
  static let shared = ListenTogether()

  enum Connection { case offline, connecting, live }

  private(set) var inParty = false
  private(set) var connection = Connection.offline
  private(set) var code = ""
  private(set) var members: [PartyMember] = []
  private(set) var you: PartyMember?
  private(set) var maxMembers = 5
  private(set) var hostOnlyControl = false
  private(set) var busy = false
  var error: String?

  var server: String {
    didSet { UserDefaults.standard.set(server, forKey: "listen_server") }
  }
  var displayName: String {
    didSet { UserDefaults.standard.set(displayName, forKey: "listen_name") }
  }

  @ObservationIgnored private weak var player: PlayerModel?
  @ObservationIgnored private var token = ""
  @ObservationIgnored private var base = ""
  @ObservationIgnored private var playback = PartyPlayback()
  @ObservationIgnored private var appliedSeq: Int64 = -1
  @ObservationIgnored private var socket: URLSessionWebSocketTask?
  @ObservationIgnored private var loop: Task<Void, Never>?
  @ObservationIgnored private var ticker: Task<Void, Never>?
  @ObservationIgnored private var offsets: [(offset: Int64, round: Int64, at: Int64)] = []
  @ObservationIgnored private var suppressUntil: Int64 = 0
  @ObservationIgnored private var snapTrack: String?
  @ObservationIgnored private var snapPlaying = false
  @ObservationIgnored private var lastPosition = 0.0
  @ObservationIgnored private var lastPositionAt: Int64 = 0

  var canControl: Bool { (you?.isHost ?? false) || !hostOnlyControl }
  var isHost: Bool { you?.isHost ?? false }

  private init() {
    server = UserDefaults.standard.string(forKey: "listen_server") ?? ""
    displayName = UserDefaults.standard.string(forKey: "listen_name") ?? ""
  }

  func attach(player: PlayerModel) { self.player = player }

  private var userId: String {
    if let value = UserDefaults.standard.string(forKey: "listen_user") { return value }
    let value = UUID().uuidString
    UserDefaults.standard.set(value, forKey: "listen_user")
    return value
  }

  private var deviceId: String {
    if let value = UserDefaults.standard.string(forKey: "listen_device") { return value }
    let value = UUID().uuidString
    UserDefaults.standard.set(value, forKey: "listen_device")
    return value
  }

  private static func localNow() -> Int64 { Int64(ProcessInfo.processInfo.systemUptime * 1000) }

  private func serverNow() -> Int64? {
    guard let best = offsets.min(by: { $0.round < $1.round }) else { return nil }
    return Self.localNow() + best.offset
  }

  static func parseInvite(_ text: String) -> (code: String, server: String?) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true {
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      let server = components?.queryItems?.first(where: { $0.name == "server" })?.value
      return (url.lastPathComponent.uppercased(), server)
    }
    return (trimmed.uppercased(), nil)
  }

  func start() { Task { await enter(create: true, code: "") } }

  func join(_ input: String) {
    let parsed = Self.parseInvite(input)
    if let found = parsed.server, server.isEmpty { server = found }
    Task { await enter(create: false, code: parsed.code) }
  }

  private func enter(create: Bool, code: String) async {
    guard !busy, !inParty else { return }
    error = nil
    let address = PartyAPI.normalize(server)
    guard !address.isEmpty else {
      error = String(localized: "Enter a server address to use Listen Together.")
      return
    }
    if !create, code.isEmpty {
      error = String(localized: "Enter a party code.")
      return
    }
    busy = true
    defer { busy = false }
    let name = displayName.isEmpty ? UIDevice.current.name : displayName
    do {
      let membership =
        create
        ? try await PartyAPI.create(base: address, userId: userId, deviceId: deviceId, name: name)
        : try await PartyAPI.join(base: address, code: code, userId: userId, deviceId: deviceId, name: name)
      base = address
      token = membership.token
      self.code = membership.code
      you = membership.you
      members = membership.members
      maxMembers = membership.maxMembers
      hostOnlyControl = membership.hostOnlyControl
      playback = membership.playback
      appliedSeq = -1
      offsets = []
      inParty = true
      connection = .connecting
      connect()
      startTicker()
      if membership.playback.track != nil { converge(membership.playback) }
    } catch {
      self.error = error.localizedDescription
    }
  }

  func leave() {
    let address = base
    let currentCode = code
    let currentToken = token
    reset()
    Task { await PartyAPI.leave(base: address, code: currentCode, token: currentToken) }
  }

  private func reset() {
    loop?.cancel()
    ticker?.cancel()
    socket?.cancel(with: .goingAway, reason: nil)
    socket = nil
    loop = nil
    ticker = nil
    inParty = false
    connection = .offline
    code = ""
    members = []
    you = nil
    token = ""
    playback = PartyPlayback()
  }

  private func socketURL() -> URL? {
    let scheme = base.hasPrefix("https://") ? "wss://" + base.dropFirst(8) : "ws://" + base.dropFirst(7)
    return URL(string: scheme + "/ws/parties/" + code)
  }

  private func connect() {
    loop?.cancel()
    loop = Task { [weak self] in
      var attempt = 0
      while !Task.isCancelled {
        guard let self, self.inParty, let url = self.socketURL() else { return }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + self.token, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .default)
        let task = session.webSocketTask(with: request)
        self.socket = task
        self.connection = .connecting
        task.resume()
        let pinger = Task { [weak self] in
          while !Task.isCancelled {
            self?.send(["type": "ping", "clientMs": Self.localNow()])
            if let self, let player = self.player {
              self.send(["type": "report", "positionMs": Int64(player.position * 1000), "isPlaying": player.isPlaying])
            }
            try? await Task.sleep(for: .seconds(5))
          }
        }
        await self.read(task)
        pinger.cancel()
        session.invalidateAndCancel()
        guard !Task.isCancelled, self.inParty else { return }
        attempt += 1
        self.connection = .connecting
        try? await Task.sleep(for: .milliseconds(min(500 << min(attempt, 6), 30_000)))
      }
    }
  }

  private func read(_ task: URLSessionWebSocketTask) async {
    while !Task.isCancelled {
      let message: URLSessionWebSocketTask.Message
      do { message = try await task.receive() } catch { return }
      switch message {
      case .string(let text): handle(text)
      case .data(let data): handle(String(decoding: data, as: UTF8.self))
      @unknown default: break
      }
    }
  }

  func send(_ object: [String: Any]) {
    guard let socket, let data = try? JSONSerialization.data(withJSONObject: object) else { return }
    socket.send(.string(String(decoding: data, as: UTF8.self))) { _ in }
  }

  func control(_ action: String, _ payload: [String: Any] = [:]) {
    var object = payload
    object["type"] = "control"
    object["action"] = action
    send(object)
  }

  private func parseMembers(_ json: [String: Any]) {
    members = (json["members"] as? [[String: Any]] ?? []).compactMap(PartyMember.init)
    if let id = you?.memberId, let me = members.first(where: { $0.memberId == id }) { you = me }
  }

  private func handle(_ text: String) {
    guard let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
      let type = object["type"] as? String
    else { return }
    switch type {
    case "welcome":
      connection = .live
      if let me = (object["you"] as? [String: Any]).flatMap(PartyMember.init) { you = me }
      if let party = object["party"] as? [String: Any] {
        parseMembers(party)
        maxMembers = (party["maxMembers"] as? NSNumber)?.intValue ?? maxMembers
        hostOnlyControl = party["hostOnlyControl"] as? Bool ?? hostOnlyControl
        if let state = party["playback"] as? [String: Any] { accept(PartyPlayback(state), force: true) }
      }
    case "state":
      if let state = object["playback"] as? [String: Any] { accept(PartyPlayback(state), force: false) }
    case "members":
      parseMembers(object)
      maxMembers = (object["maxMembers"] as? NSNumber)?.intValue ?? maxMembers
      hostOnlyControl = object["hostOnlyControl"] as? Bool ?? hostOnlyControl
    case "pong":
      let sent = (object["clientMs"] as? NSNumber)?.int64Value ?? 0
      let serverMs = (object["serverMs"] as? NSNumber)?.int64Value ?? 0
      let received = Self.localNow()
      let round = max(0, received - sent)
      offsets.append((serverMs - (sent + round / 2), round, received))
      if offsets.count > 12 { offsets.removeFirst() }
    case "error":
      error = object["message"] as? String ?? object["error"] as? String
    case "bye":
      error = object["reason"] as? String
      reset()
    default:
      break
    }
  }

  private func accept(_ incoming: PartyPlayback, force: Bool) {
    guard force || incoming.seq > appliedSeq else { return }
    appliedSeq = incoming.seq
    playback = incoming
    converge(incoming)
  }

  private func expectedPositionMs(_ state: PartyPlayback) -> Int64 {
    guard state.isPlaying, let now = serverNow() else { return state.positionMs }
    return max(0, state.positionMs + (now - state.anchorMs))
  }

  private func converge(_ state: PartyPlayback) {
    guard let player else { return }
    suppressUntil = Self.localNow() + 4000
    guard let track = state.track else {
      if player.isPlaying { player.pause() }
      return
    }
    if player.current?.videoId != track.videoId {
      let song = Song(
        videoId: track.videoId, title: track.title, artist: track.artist,
        thumbnailURL: track.thumbnailURL.flatMap(URL.init(string:)))
      player.play(song, context: [song], source: "Listen Together")
      snapTrack = track.videoId
      return
    }
    if state.isPlaying, !player.isPlaying { player.resume() }
    if !state.isPlaying, player.isPlaying { player.pause() }
    let target = Double(expectedPositionMs(state)) / 1000
    if player.duration > 0, abs(player.position - target) > 0.75 { player.seek(target) }
    snapTrack = track.videoId
    snapPlaying = state.isPlaying
  }

  private func startTicker() {
    ticker?.cancel()
    ticker = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(500))
        self?.tick()
      }
    }
  }

  private func tick() {
    guard inParty, connection == .live, let player else { return }
    let now = Self.localNow()
    let elapsed = Double(now - lastPositionAt) / 1000
    let expected = lastPosition + (player.isPlaying ? elapsed : 0)
    let jumped = player.duration > 0 && abs(player.position - expected) > 2.5
    lastPosition = player.position
    lastPositionAt = now
    if now < suppressUntil {
      snapTrack = player.current?.videoId
      snapPlaying = player.isPlaying
      if let track = playback.track, player.current?.videoId == track.videoId, player.duration > 0 {
        converge(playback)
      }
      return
    }
    guard canControl else {
      if let track = playback.track, player.current?.videoId != track.videoId || player.isPlaying != playback.isPlaying {
        converge(playback)
      }
      return
    }
    let localId = player.current?.videoId
    if let current = player.current, localId != snapTrack {
      snapTrack = localId
      snapPlaying = player.isPlaying
      let track = PartyTrack(
        videoId: current.videoId, title: current.title, artist: current.artist,
        thumbnailURL: current.thumbnailURL?.absoluteString)
      control("setTrack", ["track": track.json])
      suppressUntil = now + 2000
      return
    }
    if player.isPlaying != snapPlaying {
      snapPlaying = player.isPlaying
      control(player.isPlaying ? "play" : "pause")
      suppressUntil = now + 1500
      return
    }
    if jumped {
      control("seek", ["positionMs": Int64(player.position * 1000)])
      suppressUntil = now + 1500
    }
  }

  func setHostOnly(_ value: Bool) { control("setHostOnlyControl", ["enabled": value]) }
  func kick(_ member: PartyMember) { control("kick", ["memberId": member.memberId]) }
}
