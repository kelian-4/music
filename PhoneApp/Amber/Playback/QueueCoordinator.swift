import Foundation


enum QueueCoordinator {
  static func entry(_ song: Song, tier: QueueTier) -> Song {
    var entry = song
    entry.queueEntryID = entry.queueEntryID ?? UUID()
    entry.queueTier = tier
    return entry
  }
  static func context(_ songs: [Song], selected: Int, current: [Song], index: Int) -> [Song] {
    guard !songs.isEmpty else { return [] }
    let selected = min(max(0, selected), songs.count - 1)
    let manual =
      current.indices.contains(index)
      ? current.dropFirst(index + 1).filter { $0.queueTier == .user } : []
    let entries = songs.map { entry($0, tier: .context) }
    return Array(entries.prefix(selected + 1)) + manual + entries.dropFirst(selected + 1)
  }
  static func manualInsertion(in queue: [Song], index: Int, playNext: Bool) -> Int {
    guard !queue.isEmpty else { return 0 }
    let start = min(max(0, index + 1), queue.count)
    if playNext { return start }
    return queue.indices.dropFirst(start).first { queue[$0].queueTier != .user } ?? queue.count
  }
  static func jump(in queue: [Song], index: Int, target: Int) -> (queue: [Song], index: Int)? {
    guard queue.indices.contains(index), queue.indices.contains(target), target > index else {
      return nil
    }
    let targetSong = queue[target]
    let future = Array(queue.dropFirst(index + 1))
    let afterTarget = Array(queue.dropFirst(target + 1))
    let manual = future.filter { $0.queueTier == .user }
    let followingAutoplay = afterTarget.filter { $0.queueTier == .autoplay }
    let upcoming: [Song]
    switch targetSong.queueTier ?? .context {
    case .autoplay:
      upcoming = [entry(targetSong, tier: .context)] + manual + followingAutoplay
    case .context:
      upcoming =
        [targetSong] + manual + afterTarget.filter { ($0.queueTier ?? .context) == .context }
        + followingAutoplay
    case .user:
      upcoming =
        [targetSong] + afterTarget.filter { $0.queueTier == .user }
        + future.filter { ($0.queueTier ?? .context) == .context }
        + future.filter { $0.queueTier == .autoplay }
    }
    let history = Array(queue.prefix(index + 1))
    return (history + upcoming, history.count)
  }
  static func sections(_ songs: [Song], shuffled: Bool = false, avoidIdentity: Bool = false)
    -> [Song]
  {
    let manual = songs.filter { $0.queueTier == .user }
    func section(_ tier: QueueTier) -> [Song] {
      let original = songs.filter { ($0.queueTier ?? .context) == tier }
      guard shuffled else { return original }
      let result = original.shuffled()
      if avoidIdentity && original.count > 1 && result == original {
        return Array(result.dropFirst()) + [result[0]]
      }
      return result
    }
    return manual + section(.context) + section(.autoplay)
  }

  static func consumedManualIndices(in queue: [Song], index: Int) -> [Int] {
    guard queue.indices.contains(index), (queue[index].queueTier ?? .context) == .context
    else { return [] }
    return queue.indices.prefix(index).filter { queue[$0].queueTier == .user }
  }

}
