import Foundation

/// Cuts a settings export down to what a diagnostics file may carry.
public enum DiagnosticsSettingsRedaction {
    /// An allow-list: switches, numbers, and picks from a setting's own list (`choices`, by option id).
    /// Free text never passes, so snippets, tiles, profiles, names and interview notes stay on the Mac.
    public static func strip(_ settings: Data, choices: [String: Set<String>] = [:]) -> Data {
        guard let root = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any] else { return Data("{}".utf8) }
        var kept: [String: Any] = [:]
        if root["format"] as? String == "zeus.settings" { kept["format"] = "zeus.settings" }
        if let version = root["version"] as? NSNumber { kept["version"] = version }
        kept["options"] = ((root["options"] as? [String: Any]) ?? [:]).filter { id, value in
            if value is NSNumber { return true }
            guard let text = value as? String else { return false }
            return choices[id]?.contains(text) == true
        }
        kept["app"] = ((root["app"] as? [String: Any]) ?? [:]).filter { $0.value is NSNumber }
        return (try? JSONSerialization.data(withJSONObject: kept, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
    }
}
