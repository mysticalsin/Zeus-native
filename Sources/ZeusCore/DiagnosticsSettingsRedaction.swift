import Foundation

/// Takes the owner's own content out of a settings export before it goes in a diagnostics file.
public enum DiagnosticsSettingsRedaction {
    public static func strip(_ settings: Data, choices: [String: Set<String>] = [:]) -> Data {
        guard var root = (try? JSONSerialization.jsonObject(with: settings)) as? [String: Any] else { return Data("{}".utf8) }
        // Snippet text, quick panel tiles and radial profiles are the owner's own content.
        root["dotfiles"] = nil
        return (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
    }
}
