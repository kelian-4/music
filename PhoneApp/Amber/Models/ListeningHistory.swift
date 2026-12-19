import Foundation
import Observation


struct ListeningRecorder {
  struct Contribution: Equatable {
    let milliseconds: Int64
    let countsAsPlay: Bool
  }
  private var currentID: String?
  private var lastSample: Int64 = 0
  private var played: Int64 = 0
  private var counted = false

  mutating func sample(id: String, durationMs: Int64, nowMs: Int64) -> Contribution? {
    guard id == currentID else {
      currentID = id
      lastSample = nowMs
      played = 0
      counted = false
      return nil
    }
    if lastSample < 0 {
      lastSample = nowMs
      return nil
    }
    let step = min(8_000, max(0, nowMs - lastSample))
    lastSample = nowMs
    guard step > 0 else { return nil }
    played += step
    let threshold = durationMs > 0 ? max(30_000, min(durationMs / 2, 240_000)) : 30_000
    let counts = !counted && played >= threshold
    if counts { counted = true }
    return Contribution(milliseconds: step, countsAsPlay: counts)
  }

  mutating func stopped() { self = ListeningRecorder() }

  mutating func paused() { lastSample = -1 }
}

enum ListeningPeriod: String, CaseIterable {
  case thisMonth = "This month"
  case thisYear = "This year"
  case allTime = "All time"
}

struct ListeningTrack: Codable, Identifiable, Sendable {
  var id: String { song.id }
  var song: Song
  var milliseconds: Int64 = 0
  var plays = 0
  var last: Date = .distantPast
}

struct ListeningName: Codable, Identifiable, Sendable {
  let id: String
  let title: String
  var subtitle: String?
  var artworkURL: URL?
  var browseID: String?
  var milliseconds: Int64 = 0
  var plays = 0
}

struct ListeningMonth: Codable, Sendable {
  let month: String
  var tracks: [String: ListeningTrack] = [:]
  var artists: [String: ListeningName] = [:]
  var albums: [String: ListeningName] = [:]
  var hours = Array(repeating: Int64(0), count: 24)
  var days: [Int: Int64] = [:]
}

struct ListeningSummary {
  var tracks: [ListeningTrack] = []
  var artists: [ListeningName] = []
  var albums: [ListeningName] = []
  var hours = Array(repeating: Int64(0), count: 24)
  var days: [String: Int64] = [:]
  var artistMonths: [String: Int] = [:]
  var milliseconds: Int64 { tracks.reduce(0) { $0 + $1.milliseconds } }
  var plays: Int { tracks.reduce(0) { $0 + $1.plays } }
  var longestDay: (date: Date, milliseconds: Int64)? {
    guard let peak = days.max(by: {
      if $0.value != $1.value { return $0.value < $1.value }
      return $0.key > $1.key
    }), peak.value > 0 else { return nil }
    let parts = peak.key.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, let date = Calendar(identifier: .gregorian).date(
      from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
    ) else { return nil }
    return (date, peak.value)
  }
  var monthlyListening: [Int64] {
    var totals = Array(repeating: Int64(0), count: 12)
    for (date, milliseconds) in days {
      let parts = date.split(separator: "-")
      guard parts.count == 3, let month = Int(parts[1]), (1...12).contains(month) else { continue }
      totals[month - 1] += milliseconds
    }
    return totals
  }
}

struct AnnualReplay {
  struct Album: Identifiable {
    let id: String
    let title: String
    let artist: String
    let tracks: [ListeningTrack]
    var artworkURL: URL? { tracks.lazy.compactMap(\.song.thumbnailURL).first }
    var milliseconds: Int64 { tracks.reduce(0) { $0 + $1.milliseconds } }
    let trackCount: Int
  }

  static let featuredYear = 2026
  let year: Int
  let summary: ListeningSummary
  let rankedTracks: [ListeningTrack]
  let playlist: [Song]
  let albums: [Album]
  var peakMonthTrack: Song? = nil

  var peakMonth: Int? {
    let months = summary.monthlyListening
    guard let peak = months.indices.max(by: { months[$0] < months[$1] }), months[peak] > 0 else {
      return nil
    }
    return peak + 1
  }

  init(year: Int, summary: ListeningSummary) {
    self.year = year
    self.summary = summary
    let qualified = summary.tracks.filter { $0.plays > 0 }
    let tracks = qualified.isEmpty ? summary.tracks.filter { $0.milliseconds > 0 } : qualified
    rankedTracks = tracks.sorted {
      if $0.plays != $1.plays { return $0.plays > $1.plays }
      if $0.milliseconds != $1.milliseconds { return $0.milliseconds > $1.milliseconds }
      return $0.id < $1.id
    }
    playlist = rankedTracks.prefix(100).map(\.song)
    let albumTracks = summary.tracks.filter {
      $0.milliseconds > 0 && $0.song.albumName?.isEmpty == false
    }
    let keys = Dictionary(grouping: albumTracks) { track in
      track.song.albumBrowseId ?? [
        track.song.albumName ?? "", ListeningHistory.primaryArtist(track.song.artist) ?? track.song.artist,
      ].joined(separator: "\u{1f}").lowercased()
    }
    albums = keys.compactMap { key, songs in
      let sorted = songs.sorted {
        if $0.milliseconds != $1.milliseconds { return $0.milliseconds > $1.milliseconds }
        return $0.id < $1.id
      }
      guard let first = sorted.first, let title = first.song.albumName else { return nil }
      let heardTitles = Set(sorted.filter { track in
        let duration = track.song.durationSeconds
        let minimum = duration > 0 ? min(30, duration / 2) : 30
        return track.plays > 0 || Double(track.milliseconds) >= minimum * 1000
      }.map { $0.song.title.trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      }.filter { !$0.isEmpty })
      guard heardTitles.count >= 2 else { return nil }
      let artist = ListeningHistory.primaryArtist(first.song.artist) ?? first.song.artist
      return Album(id: key, title: title, artist: artist, tracks: sorted, trackCount: heardTitles.count)
    }.sorted {
      if $0.milliseconds != $1.milliseconds { return $0.milliseconds > $1.milliseconds }
      return $0.id < $1.id
    }
  }
  var hasQualifiedPlays: Bool { rankedTracks.first.map { $0.plays > 0 } ?? false }
  var title: String { "Replay \(year.formatted(.number.grouping(.never)))" }
  var playlistID: UUID {
    let value = UInt16(clamping: year)
    return UUID(uuid: (0xC3, 0x2C, 0x10, 0x66, 0x14, 0x2A, 0x4C, 0x5C, 0x9C, 0x26,
      0, 0, 0, 0, UInt8(value >> 8), UInt8(truncatingIfNeeded: value)))
  }
}

@MainActor @Observable
final class ListeningHistory {
  static let shared = ListeningHistory(
    directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("listening", isDirectory: true))
  private(set) var months: [String: ListeningMonth] = [:]
  @ObservationIgnored private let directory: URL?
  @ObservationIgnored private let writer = DispatchQueue(label: "app.amber.Amber.listening")
  @ObservationIgnored private var dirty = Set<String>()
  @ObservationIgnored private var samplesSinceFlush = 0
  nonisolated private static let separators = try! NSRegularExpression(
    pattern: #"\s*,\s*|\s+&\s+|\s+x\s+|\s+feat\.?\s+|\s+ft\.?\s+|\s+featuring\s+"#,
    options: .caseInsensitive)



  init(directory: URL? = nil) {
    self.directory = directory
    if let directory,
      let files = try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil)
    {
      for file in files where file.pathExtension == "json" {
        if let data = try? Data(contentsOf: file),
          let month = try? JSONDecoder().decode(ListeningMonth.self, from: data)
        {
          months[month.month] = month
        }
      }
    }
  }

  nonisolated static func primaryArtist(_ credit: String) -> String? {
    let range = NSRange(credit.startIndex..., in: credit)
    let split = separators.stringByReplacingMatches(
      in: credit, range: range, withTemplate: "\u{1f}")
    return split.components(separatedBy: "\u{1f}").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.first { !$0.isEmpty }
  }

  func record(
    _ song: Song, contribution: ListeningRecorder.Contribution, at date: Date = .now,
    calendar: Calendar = .current
  ) {
    guard !song.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      contribution.milliseconds > 0 || contribution.countsAsPlay
    else { return }
    let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
    let key = String(format: "%04d-%02d", parts.year!, parts.month!)
    var bucket = months.removeValue(forKey: key) ?? ListeningMonth(month: key)
    var track = bucket.tracks.removeValue(forKey: song.id) ?? ListeningTrack(song: song)
    track.milliseconds += contribution.milliseconds
    track.plays += contribution.countsAsPlay ? 1 : 0
    track.last = date
    if track.song.albumName == nil { track.song.albumName = song.albumName }
    if track.song.albumBrowseId == nil { track.song.albumBrowseId = song.albumBrowseId }
    if track.song.artistBrowseId == nil { track.song.artistBrowseId = song.artistBrowseId }
    if track.song.thumbnailURL == nil { track.song.thumbnailURL = song.thumbnailURL }
    bucket.tracks[song.id] = track
    if let name = Self.primaryArtist(song.artist) {
      Self.addName(
        to: &bucket.artists, id: name.lowercased(), title: name, subtitle: nil,
        art: song.thumbnailURL, browseID: song.artistBrowseId, contribution: contribution)
    }
    if let name = song.albumName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
      Self.addName(
        to: &bucket.albums, id: name.lowercased() + "\u{1f}" + song.artist.lowercased(),
        title: name, subtitle: song.artist, art: song.thumbnailURL, browseID: song.albumBrowseId,
        contribution: contribution)
    }
    bucket.hours[parts.hour!] += contribution.milliseconds
    bucket.days[parts.day!, default: 0] += contribution.milliseconds
    months[key] = bucket
    dirty.insert(key)
    samplesSinceFlush += 1
    if samplesSinceFlush >= 6 { flush() }
  }

  private static func addName(
    to rows: inout [String: ListeningName], id: String, title: String,
    subtitle: String?, art: URL?, browseID: String?, contribution: ListeningRecorder.Contribution
  ) {
    var entry =
      rows.removeValue(forKey: id)
      ?? ListeningName(
        id: id, title: title, subtitle: subtitle, artworkURL: art, browseID: browseID)
    entry.milliseconds += contribution.milliseconds
    entry.plays += contribution.countsAsPlay ? 1 : 0
    if entry.browseID == nil { entry.browseID = browseID }
    rows[id] = entry
  }

  func flush() {
    samplesSinceFlush = 0
    guard !dirty.isEmpty else { return }
    let obsolete = months.keys.sorted().dropLast(36)
    for key in obsolete {
      months.removeValue(forKey: key)
      dirty.remove(key)
    }
    for key in dirty {
      guard var bucket = months[key] else { continue }
      bucket.tracks = Dictionary(
        uniqueKeysWithValues: bucket.tracks.values.sorted {
          $0.milliseconds > $1.milliseconds
        }.prefix(600).map { ($0.id, $0) })
      bucket.artists = Self.trim(bucket.artists)
      bucket.albums = Self.trim(bucket.albums)
      months[key] = bucket
    }
    let snapshots = dirty.compactMap { key in months[key].map { (key, $0) } }
    dirty.removeAll()
    guard let directory else { return }
    let obsoleteKeys = Array(obsolete)
    writer.async {
      do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (key, month) in snapshots {
          let data = try JSONEncoder().encode(month)
          try data.write(to: directory.appendingPathComponent(key + ".json"), options: .atomic)
        }
        for key in obsoleteKeys {
          try? FileManager.default.removeItem(at: directory.appendingPathComponent(key + ".json"))
        }
      } catch {

      }
    }
  }

  private static func trim(_ entries: [String: ListeningName]) -> [String: ListeningName] {
    Dictionary(
      uniqueKeysWithValues: entries.values.sorted {
        $0.milliseconds > $1.milliseconds
      }.prefix(400).map { ($0.id, $0) })
  }

  func waitForWrites() async {
    await withCheckedContinuation { continuation in
      writer.async { continuation.resume() }
    }
  }

  func summary(
    _ period: ListeningPeriod = .thisYear, now: Date = .now,
    calendar: Calendar = .current
  ) -> ListeningSummary {
    let components = calendar.dateComponents([.year, .month], from: now)
    let year = String(format: "%04d", components.year!)
    let month = String(format: "%@-%02d", year, components.month!)
    return aggregate { period == .allTime || (period == .thisMonth ? $0 == month : $0.hasPrefix(year + "-")) }
  }

  func replay(year: Int = AnnualReplay.featuredYear) -> AnnualReplay {
    let prefix = String(format: "%04d-", year)
    var replay = AnnualReplay(year: year, summary: aggregate { $0.hasPrefix(prefix) })
    if let month = replay.peakMonth {
      let key = prefix + String(format: "%02d", month)
      replay.peakMonthTrack = months[key]?.tracks.values.sorted {
        if $0.milliseconds != $1.milliseconds { return $0.milliseconds > $1.milliseconds }
        if $0.plays != $1.plays { return $0.plays > $1.plays }
        return $0.id < $1.id
      }.first?.song
    }
    return replay
  }

  private func aggregate(includes: (String) -> Bool) -> ListeningSummary {
    var tracks: [String: ListeningTrack] = [:]
    var artists: [String: ListeningName] = [:]
    var albums: [String: ListeningName] = [:]
    var result = ListeningSummary()
    for (key, bucket) in months.sorted(by: { $0.key < $1.key }) {
      guard includes(key) else { continue }
      for (id, entry) in bucket.tracks {
        if var existing = tracks[id] {
          existing.milliseconds += entry.milliseconds
          existing.plays += entry.plays
          if existing.last < entry.last { existing.last = entry.last }
          if existing.song.albumName == nil { existing.song.albumName = entry.song.albumName }
          if existing.song.thumbnailURL == nil { existing.song.thumbnailURL = entry.song.thumbnailURL }
          if existing.song.artistBrowseId == nil { existing.song.artistBrowseId = entry.song.artistBrowseId }
          if existing.song.albumBrowseId == nil { existing.song.albumBrowseId = entry.song.albumBrowseId }
          tracks[id] = existing
        } else {
          tracks[id] = entry
        }
      }
      Self.merge(bucket.artists, into: &artists)
      for (id, artist) in bucket.artists where artist.milliseconds > 0 {
        result.artistMonths[id, default: 0] += 1
      }
      Self.merge(bucket.albums, into: &albums)
      for (hour, ms) in bucket.hours.prefix(24).enumerated() { result.hours[hour] += ms }
      for (day, ms) in bucket.days { result.days[key + String(format: "-%02d", day)] = ms }
    }
    result.tracks = tracks.values.sorted {
      $0.milliseconds == $1.milliseconds ? $0.plays > $1.plays : $0.milliseconds > $1.milliseconds
    }
    result.artists = artists.values.sorted {
      $0.milliseconds == $1.milliseconds ? $0.plays > $1.plays : $0.milliseconds > $1.milliseconds
    }
    result.albums = albums.values.sorted {
      $0.milliseconds == $1.milliseconds ? $0.plays > $1.plays : $0.milliseconds > $1.milliseconds
    }
    return result
  }

  private static func merge(
    _ source: [String: ListeningName], into target: inout [String: ListeningName]
  ) {
    for (key, entry) in source {
      if var existing = target[key] {
        existing.milliseconds += entry.milliseconds
        existing.plays += entry.plays
        if existing.browseID == nil { existing.browseID = entry.browseID }
        if existing.artworkURL == nil { existing.artworkURL = entry.artworkURL }
        target[key] = existing
      } else {
        target[key] = entry
      }
    }
  }
}
