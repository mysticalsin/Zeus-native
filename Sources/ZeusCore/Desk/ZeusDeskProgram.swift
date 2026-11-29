import Foundation

/// Identity of the separate Zeus Desk program. This type does not link, load, or
/// launch that executable. The program itself is GPL-3.0-or-later and stays out
/// of the Zeus binary. See `Utilities/ZeusDesk/README.md`.
public enum ZeusDeskProgram {
    public static let bundleIdentifier = "app.zeus.desk"
    public static let executableName = "ZeusDesk"
    public static let displayName = "Zeus Desk"
}
