import Foundation

enum ArtistName {
    private static let keptWhole = [
        "Tyler, The Creator", "Earth, Wind & Fire", "Crosby, Stills, Nash & Young",
        "Crosby, Stills & Nash", "Emerson, Lake & Palmer"
    ]

    static func primary(_ credit: String) -> String {
        let trimmed = credit.trimmingCharacters(in: .whitespacesAndNewlines)
        if let whole = keptWhole.first(where: { trimmed.lowercased().hasPrefix($0.lowercased()) }) {
            return String(trimmed.prefix(whole.count))
        }
        guard let separator = trimmed.range(of: ", ") else { return trimmed }
        return String(trimmed[..<separator.lowerBound])
    }

    static func albumArtist(of credits: [String]) -> String {
        let names = credits.map(primary).filter { !$0.isEmpty }
        guard !names.isEmpty else { return String(localized: "Unknown artist") }
        let counts = Dictionary(grouping: names, by: { $0 }).mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }) else { return names[0] }
        return top.value * 2 >= names.count ? top.key : String(localized: "Various Artists")
    }
}
