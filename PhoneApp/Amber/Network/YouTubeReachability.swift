import Foundation

enum YouTubeReachability {
    private actor Memory {
        private var stored: (date: Date, blocked: Bool)?

        func recent() -> Bool? {
            guard let stored, Date().timeIntervalSince(stored.date) < 60 else { return nil }
            return stored.blocked
        }

        func remember(_ blocked: Bool) {
            stored = (Date(), blocked)
        }
    }

    private static let memory = Memory()

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 4
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: configuration)
    }()

    static func isBlocked() async -> Bool {
        if let recent = await memory.recent() { return recent }
        async let neutral = reaches("https://www.apple.com/library/test/success.html")
        async let youtube = reaches("https://music.youtube.com/")
        let reachedNeutral = await neutral
        let reachedYouTube = await youtube
        let blocked = reachedNeutral && !reachedYouTube
        await memory.remember(blocked)
        return blocked
    }

    private static func reaches(_ address: String) async -> Bool {
        guard let url = URL(string: address) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        do {
            _ = try await session.data(for: request)
            return true
        } catch {
            return false
        }
    }
}
