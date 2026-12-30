import Foundation

/// Pure state machine for Finder Cut & Paste (Cmd+X -> Cmd+Option+V), F2 Rename,
/// Paste Image as PNG, and DMG app installation planning.
///
/// All switches launch off by default (`finder.cutPaste`, `finder.f2Rename`,
/// `finder.pasteImageAsPNG`, `finder.dmgInstall`, `finder.dmgAutoWatch`).
public enum FinderCutPastePolicy {
    public static let settingID = "finder.cutPaste"
    public static let f2RenameSettingID = "finder.f2Rename"
    public static let pasteImageAsPNGSettingID = "finder.pasteImageAsPNG"
    public static let finderBundleID = "com.apple.finder"

    /// Accessibility roles where Cmd+X / Cmd+V / F2 belong to text editing, never file commands.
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
        /// Rewrite F2 into Return so Finder starts inline file rename.
        case rewriteF2ToReturn
        /// Save clipboard image directly into the active Finder folder as a timestamped PNG.
        case pasteImageAsPNG
    }

    public struct State: Equatable, Sendable {
        public var cutPending: Bool = false
        /// Monotonic counter bumped whenever a cut starts, resolves, or clears so stale callbacks from an earlier Cmd+X are ignored.
        public private(set) var cutGeneration: UInt64 = 0
        /// Pasteboard change count when Cmd+X was pressed, and once Finder had copied the files.
        private var cutBaseline: Int?
        private var cutLanded: Int?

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
            control: Bool,
            pasteboardChange: Int? = nil
        ) -> ShortcutAction {
            guard enabled, frontmostBundleID == FinderCutPastePolicy.finderBundleID else {
                if !enabled { clear() }
                return .passThrough
            }
            if let role = focusedAXRole, FinderCutPastePolicy.textInputRoles.contains(role) {
                return .passThrough
            }
            let lower = keyCharacter.lowercased()
            let plainCommand = command && !option && !shift && !control
            if plainCommand && lower == "x" {
                cutGeneration &+= 1
                cutPending = true
                cutBaseline = pasteboardChange
                cutLanded = nil
                return .rewriteCutToCopy
            }
            if plainCommand && lower == "c" {
                clear()
                return .passThrough
            }
            if plainCommand && lower == "v", cutPending {
                let landed = cutLanded
                let baseline = cutBaseline
                clear()
                // A copy made since the cut (a menu, another app) must be pasted, never moved.
                // Before Finder's copy acknowledgement arrives, only an exact +1 increment can belong to our cut.
                if let now = pasteboardChange {
                    let stillOurs = landed.map { now == $0 } ?? baseline.map { now == $0 &+ 1 } ?? true
                    guard stillOurs else { return .passThrough }
                }
                return .rewritePasteToMove
            }
            return .passThrough
        }

        /// Evaluates F2 rename and Paste Image as PNG when Finder is frontmost outside text fields.
        public static func evaluateExtraShortcut(
            f2RenameEnabled: Bool,
            pasteImageEnabled: Bool,
            frontmostBundleID: String?,
            focusedAXRole: String?,
            keyCode: UInt16,
            keyCharacter: String,
            command: Bool,
            option: Bool,
            shift: Bool,
            control: Bool,
            clipboardHasImageWithoutFiles: Bool
        ) -> ShortcutAction {
            guard frontmostBundleID == FinderCutPastePolicy.finderBundleID else { return .passThrough }
            if let role = focusedAXRole, FinderCutPastePolicy.textInputRoles.contains(role) {
                return .passThrough
            }
            let noMods = !command && !option && !shift && !control
            if f2RenameEnabled && noMods && keyCode == 120 {
                return .rewriteF2ToReturn
            }
            let plainCommand = command && !option && !shift && !control
            if pasteImageEnabled && plainCommand && keyCharacter.lowercased() == "v" && clipboardHasImageWithoutFiles {
                return .pasteImageAsPNG
            }
            return .passThrough
        }

        /// The pasteboard change count seen once Finder has handled the rewritten copy.
        public mutating func noteCutLanded(_ change: Int) {
            noteCutLanded(change, generation: cutGeneration)
        }

        /// Generation-scoped copy acknowledgement so a late timer from an earlier Cmd+X never tags a newer cut.
        public mutating func noteCutLanded(_ change: Int, generation: UInt64) {
            guard cutPending, generation == cutGeneration, change != cutBaseline else { return }
            cutLanded = change
        }

        /// Finder never copied anything for this Cmd+X (nothing was selected), so there is nothing to move.
        public mutating func cutNeverLanded(after baseline: Int) {
            cutNeverLanded(after: baseline, generation: cutGeneration)
        }

        /// Generation-scoped timeout cancellation so a stale timeout never cancels a newer Cmd+X.
        public mutating func cutNeverLanded(after baseline: Int, generation: UInt64) {
            guard generation == cutGeneration, cutBaseline == baseline, cutLanded == nil else { return }
            clear()
        }

        public mutating func clear() {
            if cutPending || cutBaseline != nil || cutLanded != nil {
                cutGeneration &+= 1
            }
            cutPending = false
            cutBaseline = nil
            cutLanded = nil
        }
    }
}

/// Pure DMG installation plan that preserves a rollback copy before replacing an existing installed app.
public enum DMGInstallPolicy {
    public static let settingID = "finder.dmgInstall"
    public static let autoWatchSettingID = "finder.dmgAutoWatch"
    public static let optOutSentinel = ".zeus-no-install"
    public static let secondaryOptOutSentinel = ".no-install"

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

    public enum WatchDecision: Equatable, Sendable {
        case ignore(reason: String)
        case offerInstall(appName: String, requiresExplicitTrashConfirmation: Bool)
    }

    /// Returns all candidate ancestor sentinel file paths from the backing DMG's directory up to `/`
    /// so placing `.zeus-no-install` (or `.no-install`) in a build folder suppresses prompts for
    /// images inside it and all its subfolders.
    public static func ancestorSentinelPaths(forBackingImagePath backingImagePath: String?) -> [String] {
        guard let raw = backingImagePath?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.hasPrefix("/") else { return [] }
        var dir = (raw as NSString).deletingLastPathComponent
        var paths: [String] = []
        var visited: Set<String> = []
        while !dir.isEmpty && !visited.contains(dir) {
            visited.insert(dir)
            paths.append((dir as NSString).appendingPathComponent(optOutSentinel))
            paths.append((dir as NSString).appendingPathComponent(secondaryOptOutSentinel))
            if dir == "/" { break }
            dir = (dir as NSString).deletingLastPathComponent
        }
        return paths
    }

    /// Evaluates whether a newly mounted volume should trigger the opt-in DMG install offer.
    /// Respects `.zeus-no-install` (both on the volume and in ancestor folders of the backing DMG),
    /// skips hidden/non-browsable/temp/system volumes, and forces explicit Trash confirmation
    /// whenever the backing DMG is untagged and lives outside `~/Downloads`.
    public static func evaluateMountedVolume(
        autoWatchEnabled: Bool,
        volumePath: String,
        topLevelEntries: [String],
        backingImagePath: String?,
        downloadsDirectory: String,
        hasQuarantineAttribute: Bool,
        volumeIsBrowsable: Bool = true,
        ancestorHasOptOutSentinel: Bool = false
    ) -> WatchDecision {
        guard autoWatchEnabled else { return .ignore(reason: "disabled") }
        guard volumeIsBrowsable else { return .ignore(reason: "hidden-non-browsable-volume") }
        let trimmed = volumePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/Volumes/"), trimmed.count > "/Volumes/".count else {
            return .ignore(reason: "not-user-volume")
        }
        let name = (trimmed as NSString).lastPathComponent
        if name.hasPrefix(".")
            || name.localizedCaseInsensitiveContains("Time Machine")
            || name.localizedCaseInsensitiveContains("Recovery")
            || name.localizedCaseInsensitiveContains("Xcode")
            || name.localizedCaseInsensitiveContains("Simulator") {
            return .ignore(reason: "system-or-hidden-volume")
        }
        if let dmg = backingImagePath {
            if dmg.hasPrefix("/tmp/") || dmg.hasPrefix("/private/tmp/") || dmg.hasPrefix("/var/folders/")
                || dmg.contains("/.") {
                return .ignore(reason: "temp-or-hidden-image")
            }
        }
        if ancestorHasOptOutSentinel || topLevelEntries.contains(optOutSentinel) || topLevelEntries.contains(secondaryOptOutSentinel) {
            return .ignore(reason: "opt-out-sentinel")
        }
        guard let appBundle = topLevelEntries.first(where: { $0.hasSuffix(".app") && !$0.hasPrefix(".") }) else {
            return .ignore(reason: "no-app-bundle")
        }
        let inDownloads: Bool = {
            guard let dmg = backingImagePath, !downloadsDirectory.isEmpty else { return false }
            let prefix = downloadsDirectory.hasSuffix("/") ? downloadsDirectory : (downloadsDirectory + "/")
            return dmg.hasPrefix(prefix)
        }()
        let needsConfirm = !(inDownloads || hasQuarantineAttribute)
        return .offerInstall(appName: appBundle, requiresExplicitTrashConfirmation: needsConfirm)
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

/// Pure clean-room Finder New File template catalog and collision-free naming policy.
public enum FinderNewFilePolicy {
    public static let settingID = "finder.newFile"
    public static let defaultTemplateSettingID = "finder.newFileDefaultTemplate"

    public struct Template: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var fileExtension: String
        public var defaultBaseName: String
        public var symbol: String
        public var initialContent: String
        public var customSourcePath: String?

        public init(
            id: String,
            title: String,
            fileExtension: String,
            defaultBaseName: String = "Untitled",
            symbol: String = "doc",
            initialContent: String = "",
            customSourcePath: String? = nil
        ) {
            self.id = id
            self.title = title
            self.fileExtension = fileExtension
            self.defaultBaseName = defaultBaseName
            self.symbol = symbol
            self.initialContent = initialContent
            self.customSourcePath = customSourcePath
        }
    }

    public static let builtInTemplates: [Template] = [
        Template(id: "txt", title: "Plain Text", fileExtension: "txt", symbol: "doc.plaintext", initialContent: ""),
        Template(id: "md", title: "Markdown", fileExtension: "md", symbol: "doc.richtext", initialContent: "# Untitled\n\n"),
        Template(
            id: "rtf",
            title: "Rich Text",
            fileExtension: "rtf",
            symbol: "doc.text",
            initialContent: "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs24 }"
        ),
        Template(id: "json", title: "JSON", fileExtension: "json", symbol: "curlybraces", initialContent: "{\n  \n}\n"),
        Template(id: "csv", title: "CSV Spreadsheet", fileExtension: "csv", symbol: "tablecells", initialContent: "Column 1,Column 2\n"),
        Template(
            id: "html",
            title: "HTML Document",
            fileExtension: "html",
            symbol: "chevron.left.forwardslash.chevron.right",
            initialContent: "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n  <meta charset=\"utf-8\">\n  <title>Untitled</title>\n</head>\n<body>\n</body>\n</html>\n"
        ),
        Template(id: "sh", title: "Shell Script", fileExtension: "sh", defaultBaseName: "script", symbol: "terminal", initialContent: "#!/usr/bin/env bash\nset -euo pipefail\n\n"),
        Template(id: "swift", title: "Swift Source", fileExtension: "swift", defaultBaseName: "Main", symbol: "swift", initialContent: "import Foundation\n\n"),
        Template(id: "py", title: "Python Script", fileExtension: "py", defaultBaseName: "script", symbol: "chevron.left.forwardslash.chevron.right", initialContent: "#!/usr/bin/env python3\n\n"),
    ]

    /// Strips path separators, leading dots, and control characters so a file name can never escape the target folder.
    public static func sanitizedBaseName(_ raw: String, fallback: String = "Untitled") -> String {
        let stripped = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { !$0.isNewline && $0 != "\u{0000}" }
        var cleaned = String(stripped)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(120))
    }

    /// Generates a collision-free file name inside a folder (e.g. `Untitled.txt`, `Untitled 2.txt`, `Untitled 3.txt`).
    public static func uniqueFileName(
        baseName: String,
        fileExtension: String,
        existingNames: Set<String>
    ) -> String {
        var safeBase = sanitizedBaseName(baseName)
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". \t\n"))
        if !ext.isEmpty {
            let suffix = ".\(ext)"
            if safeBase.count > suffix.count, safeBase.lowercased().hasSuffix(suffix.lowercased()) {
                safeBase = String(safeBase.dropLast(suffix.count))
            }
        }
        let lowerExisting = Set(existingNames.map { $0.lowercased() })
        func format(_ n: Int?) -> String {
            let stem = n.map { "\(safeBase) \($0)" } ?? safeBase
            return ext.isEmpty ? stem : "\(stem).\(ext)"
        }
        let first = format(nil)
        if !lowerExisting.contains(first.lowercased()) { return first }
        for index in 2...9_999 {
            let candidate = format(index)
            if !lowerExisting.contains(candidate.lowercased()) { return candidate }
        }
        return format(Int.random(in: 10_000...99_999))
    }
}
