import Foundation

/// Pure state machine for Finder Cut & Paste (Cmd+X -> Cmd+Option+V) and DMG app installation planning.
///
/// Both switches launch off by default (`finder.cutPaste`, `finder.dmgInstall`).
public enum FinderCutPastePolicy {
    public static let settingID = "finder.cutPaste"
    public static let finderBundleID = "com.apple.finder"

    /// Accessibility roles where Cmd+X / Cmd+V belong to text editing, never file cutting.
    public static let textInputRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
    ]

    public enum ShortcutAction: Equatable, Sendable {
        /// Pass the event straight to Finder unchanged.
        case passThrough
        /// Rewrite Cmd+X into Cmd+C while remembering a pending file cut.
        case rewriteCutToCopy
        /// Rewrite Cmd+V into Finder's native Move (Cmd+Option+V) and clear pending cut.
        case rewritePasteToMove
    }

    public struct State: Equatable, Sendable {
        public var cutPending: Bool = false

        public init(cutPending: Bool = false) {
            self.cutPending = cutPending
        }

        public mutating func handleKeyDown(
            enabled: Bool,
            frontmostBundleID: String?,
            focusedAXRole: String?,
            keyCharacter: String,
            command: Bool,
            option: Bool,
            shift: Bool,
            control: Bool
        ) -> ShortcutAction {
            guard enabled, frontmostBundleID == FinderCutPastePolicy.finderBundleID else {
                if !enabled { cutPending = false }
                return .passThrough
            }
            if let role = focusedAXRole, FinderCutPastePolicy.textInputRoles.contains(role) {
                return .passThrough
            }
            let lower = keyCharacter.lowercased()
            let plainCommand = command && !option && !shift && !control
            if plainCommand && lower == "x" {
                cutPending = true
                return .rewriteCutToCopy
            }
            if plainCommand && lower == "c" {
                cutPending = false
                return .passThrough
            }
            if plainCommand && lower == "v", cutPending {
                cutPending = false
                return .rewritePasteToMove
            }
            return .passThrough
        }

        public mutating func clear() {
            cutPending = false
        }
    }
}

/// Pure DMG installation plan that preserves a rollback copy before replacing an existing installed app.
public enum DMGInstallPolicy {
    public static let settingID = "finder.dmgInstall"

    public struct Plan: Equatable, Sendable {
        public var appName: String
        public var sourceAppPath: String
        public var destinationAppPath: String
        public var rollbackPath: String?

        public init(appName: String, sourceAppPath: String, destinationAppPath: String, rollbackPath: String?) {
            self.appName = appName
            self.sourceAppPath = sourceAppPath
            self.destinationAppPath = destinationAppPath
            self.rollbackPath = rollbackPath
        }
    }

    public static func makePlan(
        mountedAppPath: String,
        applicationsDirectory: String = "/Applications",
        destinationExists: Bool,
        timestampTag: String
    ) -> Plan? {
        let trimmed = mountedAppPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.hasSuffix(".app"), !trimmed.contains("..") else { return nil }
        let appName = (trimmed as NSString).lastPathComponent
        guard !appName.isEmpty, appName != ".app" else { return nil }
        let destination = (applicationsDirectory as NSString).appendingPathComponent(appName)
        let rollback: String?
        if destinationExists {
            let baseName = (appName as NSString).deletingPathExtension
            let cleanTag = timestampTag.filter { $0.isLetter || $0.isNumber || $0 == "-" }
            let suffix = cleanTag.isEmpty ? "backup" : cleanTag
            rollback = (applicationsDirectory as NSString).appendingPathComponent("\(baseName).zeus-rollback-\(suffix).app")
        } else {
            rollback = nil
        }
        return Plan(appName: appName, sourceAppPath: trimmed, destinationAppPath: destination, rollbackPath: rollback)
    }
}
