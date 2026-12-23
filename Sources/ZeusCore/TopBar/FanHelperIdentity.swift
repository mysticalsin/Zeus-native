import Foundation

/// What the installed fan helper is, read from its bytes without ever running it.
public enum FanHelperIdentity {
    public static let protocolVersion = 2

    public static func marker(ownerUID: UInt32) -> String {
        "ZEUS-SMC-HELPER protocol=\(protocolVersion) owner=\(ownerUID);"
    }

    /// Nil when the arguments may be run; otherwise the sentence to show the person.
    public static func refusal(arguments: [String], binary: Data?, ownerUID: UInt32) -> String? {
        // Handing fans back to macOS is safe with any helper, including one from an older Zeus.
        if let command = arguments.first, command == "set-auto" || command == "set-auto-all" { return nil }
        guard let binary else { return "The fan helper is not installed." }
        if binary.range(of: Data(marker(ownerUID: ownerUID).utf8)) != nil { return nil }
        if binary.range(of: Data("ZEUS-SMC-HELPER protocol=\(protocolVersion) ".utf8)) != nil {
            return "Another account on this Mac installed the fan helper. Reinstall the fan helper to use it here."
        }
        return "The installed fan helper is out of date, so Zeus will not use it to set fan speeds. Reinstall the fan helper."
    }
}
