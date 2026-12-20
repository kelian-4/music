import Foundation

enum PlaybackFailure {
  private static let regionMarkers = [
    "your country", "this country", "your region", "this region", "your location",
    "in your territory", "country restriction", "geo",
  ]
  private static let networkMarkers = [
    "timeout", "timed out", "offline", "not connected", "connection was lost",
    "unable to resolve host", "network is unreachable", "could not connect", "cannot connect",
    "no internet", "internet connection",
  ]

  static func friendly(_ message: String, title: String?) -> String {
    let text = message.lowercased()
    let name = title ?? ""
    if regionMarkers.contains(where: { text.contains($0) }) {
      return String(localized: "Turn on a VPN, then try again.")
    }
    if networkMarkers.contains(where: { text.contains($0) }) {
      return String(localized: "Network problem: “\(name)” couldn't load. Check your connection and try again.")
    }
    return String(localized: "Couldn't play “\(name)”. Try again in a moment.")
  }
}
