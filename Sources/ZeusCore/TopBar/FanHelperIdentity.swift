import Foundation

/// What the installed fan helper is, read from its bytes without ever running it.
public enum FanHelperIdentity {
    public static let protocolVersion = 2

    public static func marker(ownerUID: UInt32) -> String {
        "ZEUS-SMC-HELPER protocol=\(protocolVersion) owner=\(ownerUID);"
    }

    /// Nil when the arguments may be run; otherwise the sentence to show the person.
    public static func refusal(arguments: [String], binary: Data?, ownerUID: UInt32) -> String? {
        nil
    }
}
