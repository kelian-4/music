import Foundation
import AmberShared

enum TrackAlbumLookup {
    struct Album {
        let name: String
        let id: String?
    }

    private struct Row: Decodable {
        let videoId: String
        let albumName: String?
        let albumId: String?
    }

    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }

    static func album(for videoId: String, timeout: TimeInterval = 6) async -> Album? {
        guard !videoId.isEmpty else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Album?, Never>) in
            let gate = Gate()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if gate.claim() { continuation.resume(returning: nil) }
            }
            AutoPlayBridge.shared.related(videoId: videoId, callback: AutoPlayAdapter { json, _ in
                guard gate.claim() else { return }
                guard let json, let data = json.data(using: .utf8),
                      let songs = try? JSONDecoder().decode([Row].self, from: data),
                      let song = songs.first(where: { $0.videoId == videoId }),
                      let name = song.albumName, !name.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: Album(name: name, id: song.albumId))
            })
        }
    }
}
