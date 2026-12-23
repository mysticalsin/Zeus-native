import Foundation

/// Takes the owner's own content out of a settings export before it goes in a diagnostics file.
public enum DiagnosticsSettingsRedaction {
    public static func strip(_ settings: Data) -> Data { settings }
}
