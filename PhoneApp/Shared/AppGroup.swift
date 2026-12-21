import Foundation

enum AppGroup {
    static let id: String = {
        var candidates: [String] = profileGroups()
        if let groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates += groups
        }
        let bundleId = Bundle.main.bundleIdentifier ?? ""
        let host = bundleId.split(separator: ".").filter { $0 != "widget" && $0 != "activities" }.joined(separator: ".")
        if !host.isEmpty { candidates.append("group." + host) }
        candidates.append("group.app.amber.Amber")
        for candidate in candidates
        where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) != nil {
            return candidate
        }
        return candidates.first ?? "group.app.amber.Amber"
    }()

    private static func profileGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)),
              let object = try? PropertyListSerialization.propertyList(
                from: Data(data[start.lowerBound..<end.upperBound]), options: [], format: nil) as? [String: Any],
              let entitlements = object["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static var available: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil
    }
}
