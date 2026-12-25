import AVFAudio
import Foundation
import Observation
import Security

struct AudioSourceConfiguration: Codable, Equatable, Identifiable, Sendable {
  var id = UUID().uuidString
  var label = ""
  var baseURL: String
  var enabled = true
  var allowDownloads = true
  var checkValidLossless = false
  var displayName: String {
    label.isEmpty ? (URL(string: baseURL)?.host ?? "Addon") : label
  }
}

struct AudioSourceSearchSection: Identifiable, Sendable {
  let id: String
  let name: String
  let songs: [Song]
  let error: String?
}

enum AudioSourceFailure: LocalizedError {
  case missing, disabled, needsOutput, downloadsOff, storage, duplicate(String)
  var errorDescription: String? {
    switch self {
    case .missing: "This recording's source has been removed. Add it again in Settings."
    case .disabled: "This recording's source is disabled. Enable it in Settings to play it."
    case .needsOutput: "This source requires a connected lossless audio output."
    case .downloadsOff: "This source permits playback only. Downloads are disabled by its server."
    case .storage: "Your audio sources could not be saved securely. Please try again."
    case .duplicate(let name): "This address is already configured as \(name)."
    }
  }
}

@MainActor @Observable
final class AudioSourceRegistry {
  static let shared: AudioSourceRegistry = {
    do {
      let data = try AudioSourceSecureStore.load()
      let configurations = try data.map {
        try JSONDecoder().decode([AudioSourceConfiguration].self, from: $0)
      } ?? []
      return AudioSourceRegistry(configurations: configurations, persist: AudioSourceSecureStore.save)
    } catch {
      let registry = AudioSourceRegistry(persist: { _ in throw AudioSourceFailure.storage })
      registry.storageError = AudioSourceFailure.storage.localizedDescription
      return registry
    }
  }()
  private(set) var configurations: [AudioSourceConfiguration]
  private(set) var revision = 0
  private(set) var health: [String: String] = [:]
  private(set) var storageError: String?
  private let persist: @MainActor (Data) throws -> Void
  private let makeClient: (String) throws -> AddonSourceClient
  private let losslessOutput: () -> Bool
  private var clients: [String: AddonSourceClient] = [:]
  private var rows: [String: AddonTrack] = [:]

  init(
    configurations: [AudioSourceConfiguration] = [],
    persist: @escaping @MainActor (Data) throws -> Void = { _ in },
    losslessOutput: @escaping () -> Bool = {
      AVAudioSession.sharedInstance().currentRoute.outputs.contains {
        [.headphones, .usbAudio, .lineOut, .HDMI].contains($0.portType)
      }
    },
    makeClient: @escaping (String) throws -> AddonSourceClient = { try AddonSourceClient(baseURL: $0) }
  ) {
    self.configurations = configurations
    self.persist = persist
    self.makeClient = makeClient
    self.losslessOutput = losslessOutput
  }

  func awaitsOutput(_ config: AudioSourceConfiguration) -> Bool {
    config.checkValidLossless && !losslessOutput()
  }
  func configuration(for id: String) -> AudioSourceConfiguration? {
    configurations.first { $0.id == id }
  }
  func downloadRefusal(for song: Song) -> String? {
    guard let key = SourceTrackKey(song.id) else { return nil }
    if key.sourceID == WebDavSource.sourceID { return nil }
    guard let config = configuration(for: key.sourceID) else {
      return AudioSourceFailure.missing.localizedDescription
    }
    if !config.enabled { return AudioSourceFailure.disabled.localizedDescription }
    if awaitsOutput(config) { return AudioSourceFailure.needsOutput.localizedDescription }
    return config.allowDownloads ? nil : AudioSourceFailure.downloadsOff.localizedDescription
  }
  func identify(_ address: String, existing: AudioSourceConfiguration? = nil) async throws
    -> AudioSourceConfiguration
  {
    let base = try AddonSourceClient.normalizedURL(address).absoluteString
    if let duplicate = configurations.first(where: { $0.id != existing?.id && $0.baseURL == base }) {
      throw AudioSourceFailure.duplicate(duplicate.displayName)
    }
    let client = try makeClient(base)
    var config = existing ?? AudioSourceConfiguration(baseURL: base)
    config.baseURL = base
    do {
      let manifest = try await client.manifest()
      config.label = manifest.name
      config.allowDownloads = manifest.allowDownloads
      config.checkValidLossless = manifest.checkValidLossless
    } catch is CancellationError { throw CancellationError() } catch {
      try await client.probeSearch()
      config.label = URL(string: base)?.host ?? "Addon"
    }
    try Task.checkCancellation()
    return config
  }
  func save(_ config: AudioSourceConfiguration) throws {
    let base = try AddonSourceClient.normalizedURL(config.baseURL).absoluteString
    if let duplicate = configurations.first(where: { $0.id != config.id && $0.baseURL == base }) {
      throw AudioSourceFailure.duplicate(duplicate.displayName)
    }
    var updated = config
    updated.baseURL = base
    var next = configurations
    if let index = next.firstIndex(where: { $0.id == config.id }) { next[index] = updated }
    else { next.append(updated) }
    try commit(next)
  }
  func setEnabled(_ id: String, _ enabled: Bool) throws {
    guard var config = configuration(for: id) else { throw AudioSourceFailure.missing }
    config.enabled = enabled
    try save(config)
  }
  func remove(_ id: String) throws { try commit(configurations.filter { $0.id != id }) }
  func reorder(_ ids: [String]) throws {
    guard ids.count == configurations.count, Set(ids) == Set(configurations.map(\.id)) else { return }
    let next = ids.compactMap { configuration(for: $0) }
    try commit(next)
  }
  private func commit(_ next: [AudioSourceConfiguration]) throws {
    do { try persist(JSONEncoder().encode(next)) } catch {
      storageError = AudioSourceFailure.storage.localizedDescription
      throw AudioSourceFailure.storage
    }
    let invalidated = configurations.filter { old in
      !next.contains { $0.id == old.id && $0.baseURL == old.baseURL && $0.enabled == old.enabled }
    }
    configurations = next
    revision += 1
    storageError = nil
    for config in invalidated {
      if let client = clients.removeValue(forKey: config.id) { Task { await client.release() } }
      rows = rows.filter { SourceTrackKey($0.key)?.sourceID != config.id }
      health[config.id] = nil
    }
  }
  private func client(for config: AudioSourceConfiguration) throws -> AddonSourceClient {
    if let client = clients[config.id] { return client }
    let client = try makeClient(config.baseURL)
    clients[config.id] = client
    return client
  }
  private func admit(_ id: String, download: Bool = false) async throws
    -> (AudioSourceConfiguration, AddonSourceClient)
  {
    guard let config = configuration(for: id) else { throw AudioSourceFailure.missing }
    guard config.enabled else { throw AudioSourceFailure.disabled }
    guard !awaitsOutput(config) else { throw AudioSourceFailure.needsOutput }
    let client = try client(for: config)
    let originalURL = config.baseURL
    if let manifest = try? await client.manifest() {
      guard var current = configuration(for: id), current.baseURL == originalURL else {
        throw CancellationError()
      }
      if current.allowDownloads != manifest.allowDownloads
        || current.checkValidLossless != manifest.checkValidLossless || current.label != manifest.name
      {
        current.allowDownloads = manifest.allowDownloads
        current.checkValidLossless = manifest.checkValidLossless
        current.label = manifest.name

        var next = configurations
        if let index = next.firstIndex(where: { $0.id == id }) { next[index] = current }
        do { try persist(JSONEncoder().encode(next)); storageError = nil }
        catch { storageError = AudioSourceFailure.storage.localizedDescription }
        configurations = next
      }
    }
    try Task.checkCancellation()
    guard let current = configuration(for: id), current.baseURL == originalURL else { throw CancellationError() }
    guard current.enabled else { throw AudioSourceFailure.disabled }
    guard !awaitsOutput(current) else { throw AudioSourceFailure.needsOutput }
    if download && !current.allowDownloads { throw AudioSourceFailure.downloadsOff }
    return (current, client)
  }
  func refreshHealth() async {
    await withTaskGroup(of: Void.self) { group in
      for config in configurations where config.enabled {
        group.addTask { await self.probeHealth(config) }
      }
    }
  }
  func search(_ query: String) async -> [AudioSourceSearchSection] {
    let snapshot = configurations
    let generation = revision
    let hits = await withTaskGroup(of: AudioSourceSearchSection?.self) { group in
      for config in snapshot where config.enabled && !awaitsOutput(config) {
        group.addTask { await self.search(config, query: query, generation: generation) }
      }
      var result: [String: AudioSourceSearchSection] = [:]
      for await hit in group { if let hit { result[hit.id] = hit } }
      return result
    }
    guard revision == generation, !Task.isCancelled else { return [] }
    return snapshot.compactMap { hits[$0.id] }
  }
  private func probeHealth(_ config: AudioSourceConfiguration) async {
    do {
      let (current, client) = try await admit(config.id)
      do { _ = try await client.manifest() }
      catch is CancellationError { throw CancellationError() }
      catch { try await client.probeSearch() }
      health[current.id] = "Connected" + (current.allowDownloads ? "" : " · Playback only")
    } catch is CancellationError {} catch {
      health[config.id] = error.localizedDescription
    }
  }
  private func search(_ config: AudioSourceConfiguration, query: String, generation: Int) async
    -> AudioSourceSearchSection?
  {
    do {
      let (current, client) = try await admit(config.id)
      let tracks = try await client.search(query)
      try Task.checkCancellation()
      guard revision == generation else { return nil }
      if rows.count > 512 { rows.removeAll() }
      var seen = Set<String>()
      let songs = tracks.filter { seen.insert($0.id).inserted }.prefix(50).map { track in
        let song = track.song(sourceID: current.id)
        rows[song.id] = track
        return song
      }
      return AudioSourceSearchSection(id: current.id, name: current.displayName, songs: songs, error: nil)
    } catch is CancellationError { return nil } catch {
      return AudioSourceSearchSection(id: config.id, name: config.displayName, songs: [], error: error.localizedDescription)
    }
  }
  func stream(_ key: SourceTrackKey, download: Bool = false) async throws -> AddonStream {
    let generation = revision
    let (_, client) = try await admit(key.sourceID, download: download)
    let result: AddonStream
    do { result = try await client.stream(key.trackID, atmos: UserDefaults.standard.bool(forKey: "dolby_atmos")) }
    catch is CancellationError { throw CancellationError() }
    catch let error as AddonError {
      if case .unsupported = error { throw error }
      guard let row = rows[key.rawValue], let url = row.streamURL else { throw error }
      result = try AddonStream(JSON(["url": url.absoluteString, "format": row.format]))
    }
    try Task.checkCancellation()
    guard revision == generation else { throw CancellationError() }
    _ = try await admit(key.sourceID, download: download)
    return result
  }
}

@MainActor private enum AudioSourceSecureStore {
  static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "app.amber.Amber.audio-sources",
    kSecAttrAccount as String: "configurations",
  ]
  static func load() throws -> Data? {
    var request = query
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = result as? Data else { throw AudioSourceFailure.storage }
    return data
  }
  static func save(_ data: Data) throws {
    let changes = [kSecValueData as String: data]
    var status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
    if status == errSecItemNotFound {
      var entry = query
      entry[kSecValueData as String] = data
      entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      status = SecItemAdd(entry as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw AudioSourceFailure.storage }
  }
}
