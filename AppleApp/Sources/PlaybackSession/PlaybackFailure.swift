import Foundation

enum PlaybackFailure {
    enum Kind { case regionBlocked, network, other }

    private static let regionMarkers = [
        "your country", "this country", "your region", "this region", "your location",
        "in your territory", "country restriction", "geo"
    ]

    private static let networkMarkers = [
        "timeout", "timed out", "offline", "not connected", "connection was lost", "unable to resolve host",
        "network is unreachable", "could not connect", "cannot connect", "no internet", "internet connection"
    ]

    static func isMissingFile(_ error: Error) -> Bool {
        let text = (error.localizedDescription + " " + String(describing: error)).lowercased()
        return text.contains("no such file") || text.contains("os error 2")
    }

    static func classify(_ error: Error) -> Kind {
        let text = (error.localizedDescription + " " + String(describing: error)).lowercased()
        if regionMarkers.contains(where: { text.contains($0) }) { return .regionBlocked }
        if let failure = error as? URLError {
            switch failure.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
                return .network
            default:
                break
            }
        }
        if networkMarkers.contains(where: { text.contains($0) }) { return .network }
        return .other
    }

    static func message(for error: Error, title: String) -> String {
        switch classify(error) {
        case .regionBlocked:
            return String(localized: "Turn on a VPN, then try again.")
        case .network:
            return String(localized: "Network problem: “\(title)” couldn't load. Check your connection and try again.")
        case .other:
            return String(localized: "Couldn't play “\(title)”. Try again in a moment.")
        }
    }
}
