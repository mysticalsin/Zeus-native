import Foundation

/// What kind of change an action makes. Computed in code, never read from the app's own words.
public enum AffordanceRiskClass: String, CaseIterable, Sendable, Codable {
    case navigation
    case view
    case edit
    case unknown
    case send
    case credential
    case script
    case delete
    case pay

    /// Only these two may skip the review card. Everything else, including `unknown`, is reviewed.
    public var mayBeUnreviewed: Bool { self == .navigation || self == .view }

    public var severity: Int {
        switch self {
        case .navigation: 0
        case .view: 1
        case .edit: 2
        case .unknown: 3
        case .send: 4
        case .credential: 5
        case .script: 6
        case .delete: 7
        case .pay: 8
        }
    }
}

public struct AffordanceRisk: Equatable, Sendable {
    public let riskClass: AffordanceRiskClass
    /// Plain reasons, for logs and the review card. Never the raw untrusted title.
    public let reasons: [String]
    /// True when the step has no inverse, so the card shows "Cannot be undone".
    public let cannotUndo: Bool

    public init(riskClass: AffordanceRiskClass, reasons: [String], cannotUndo: Bool) {
        self.riskClass = riskClass
        self.reasons = reasons
        self.cannotUndo = cannotUndo
    }

    public var requiresReview: Bool { !riskClass.mayBeUnreviewed }

    /// The more severe of two risks. Used when a step has several signals (title, path, shortcut).
    public func merged(with other: AffordanceRisk) -> AffordanceRisk {
        let winner = other.riskClass.severity > riskClass.severity ? other.riskClass : riskClass
        return AffordanceRisk(riskClass: winner, reasons: reasons + other.reasons, cannotUndo: cannotUndo || other.cannotUndo)
    }
}

/// Risk is decided here, from text we normalise ourselves. Menu titles, paths and key equivalents come from the
/// app under control and are untrusted: a title can lie, so the rules are default-deny. A step skips review only
/// if it is on a short allowlist of navigation and view commands AND nothing in its title, path or shortcut
/// looks like sending, paying, deleting or a credential.
public enum AffordanceRiskPolicy {
    // MARK: Menu items

    public static func classifyMenuItem(title: String, path: [String], shortcut: String?) -> AffordanceRisk {
        var risk = AffordanceRisk(riskClass: .unknown, reasons: [], cannotUndo: false)
        let components = path.isEmpty ? [title] : path
        var suspicious = false

        for text in components + [title] {
            let analysis = analyse(text)
            if analysis.suspicious { suspicious = true }
            if let danger = analysis.danger { risk = risk.merged(with: danger) }
        }
        if let shortcut, !shortcut.isEmpty {
            if let chord = canonicalChord(shortcut) {
                let chordRisk = classifyShortcut(chord)
                // A chord that only edits or is unknown adds nothing the title did not already say.
                if chordRisk.requiresReview, chordRisk.riskClass != .edit, chordRisk.riskClass != .unknown {
                    risk = risk.merged(with: chordRisk)
                }
            } else {
                suspicious = true
            }
        }
        if risk.riskClass.severity > AffordanceRiskClass.unknown.severity { return risk }

        if suspicious {
            return AffordanceRisk(riskClass: .unknown, reasons: ["the title has hidden or look-alike characters"], cannotUndo: false)
        }
        if let allowed = allowlistedClass(title: title, path: components) {
            return AffordanceRisk(riskClass: allowed, reasons: ["allowlisted \(allowed.rawValue) command"], cannotUndo: false)
        }
        let folded = analyse(title).folded
        if editVerbs.contains(where: { folded.hasPrefix($0) }) {
            return AffordanceRisk(riskClass: .edit, reasons: ["changes content"], cannotUndo: false)
        }
        return AffordanceRisk(riskClass: .unknown, reasons: ["not on the allowlist"], cannotUndo: false)
    }

    private static let editVerbs = [
        "save", "new", "copy", "cut", "paste", "undo", "redo", "rename", "duplicate", "add", "create", "insert",
        "edit", "move", "open", "import", "export", "select", "format", "make", "change", "set", "print", "close",
    ]

    /// The only commands that may skip review: by top-level menu AND by what the title says it does.
    private static func allowlistedClass(title: String, path: [String]) -> AffordanceRiskClass? {
        guard path.count >= 2, path.count <= 3, let top = path.first else { return nil }
        let folded = analyse(title).folded
        guard !folded.isEmpty, folded.count <= 40 else { return nil }
        let menu = analyse(top).folded
        let viewPrefixes = [
            "show ", "hide ", "zoom in", "zoom out", "actual size", "enter full screen", "exit full screen",
            "as icons", "as list", "as columns", "as gallery", "minimize", "zoom",
        ]
        let navigationPrefixes = ["back", "forward", "go to ", "select next", "select previous", "next ", "previous "]
        switch menu {
        case "view":
            return viewPrefixes.contains(where: { folded.hasPrefix($0) }) ? .view : nil
        case "window":
            if navigationPrefixes.contains(where: { folded.hasPrefix($0) }) { return .navigation }
            return viewPrefixes.contains(where: { folded.hasPrefix($0) }) ? .view : nil
        case "go":
            return navigationPrefixes.contains(where: { folded.hasPrefix($0) }) ? .navigation : nil
        default:
            return nil
        }
    }

    // MARK: Text analysis

    struct TextAnalysis {
        /// Lowercased, accent-folded, invisible characters removed, whitespace collapsed.
        var folded: String
        /// Letters and digits only, so "D.e.l.e.t.e" and "De lete" still match "delete".
        var compact: String
        var suspicious: Bool
        var danger: AffordanceRisk?
    }

    private static let payWords = ["pay", "purchase", "buy", "checkout", "subscribe", "donate"]
    private static let deleteWords = [
        "delete", "erase", "remove", "trash", "discard", "destroy", "wipe", "empty", "clear", "reset", "uninstall", "shred", "format",
    ]
    private static let sendWords = [
        "send", "submit", "post", "publish", "share", "upload", "confirm", "approve", "accept", "authorize", "allow",
        "agree", "invite", "transmit", "deliver", "tweet", "email",
    ]
    private static let credentialWords = ["password", "passcode", "signin", "login", "logout", "signout", "credential", "keychain", "token", "secret"]

    static func analyse(_ raw: String) -> TextAnalysis {
        var suspicious = raw.unicodeScalars.count > 60
        var kept = String.UnicodeScalarView()
        for scalar in raw.precomposedStringWithCompatibilityMapping.unicodeScalars {
            if scalar == "\n" || scalar == "\r" || scalar == "\t" {
                // A line break inside a menu title is smuggling: no real menu item has one.
                suspicious = true
                kept.append(" ")
                continue
            }
            switch scalar.properties.generalCategory {
            case .format, .control, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator:
                // Zero-width, soft hyphen, bidi override: they change what a reader sees, so drop and distrust.
                suspicious = true
            default:
                kept.append(scalar)
            }
        }
        var folded = String(kept).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        folded = folded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // A letter outside Latin script cannot be folded to Latin, so a look-alike (Cyrillic "e") stays hidden.
        if folded.unicodeScalars.contains(where: { $0.properties.isAlphabetic && $0.value > 0x024F }) { suspicious = true }
        let compact = String(String.UnicodeScalarView(folded.unicodeScalars.filter { $0.properties.numericType != nil || $0.properties.isAlphabetic }))

        var danger: AffordanceRisk?
        func note(_ riskClass: AffordanceRiskClass, _ reason: String, cannotUndo: Bool) {
            let found = AffordanceRisk(riskClass: riskClass, reasons: [reason], cannotUndo: cannotUndo)
            danger = danger.map { $0.merged(with: found) } ?? found
        }
        if payWords.contains(where: { compact.contains($0) }) { note(.pay, "mentions paying or buying", cannotUndo: true) }
        if deleteWords.contains(where: { compact.contains($0) }) { note(.delete, "mentions deleting", cannotUndo: true) }
        if sendWords.contains(where: { compact.contains($0) }) { note(.send, "mentions sending or submitting", cannotUndo: true) }
        if credentialWords.contains(where: { compact.contains($0) }) { note(.credential, "mentions credentials", cannotUndo: false) }
        return TextAnalysis(folded: folded, compact: compact, suspicious: suspicious, danger: danger)
    }

    // MARK: Key chords

    private static let modifierNames: [String: String] = [
        "cmd": "cmd", "command": "cmd", "\u{2318}": "cmd", "meta": "cmd", "super": "cmd",
        "ctrl": "ctrl", "control": "ctrl", "\u{2303}": "ctrl",
        "opt": "opt", "option": "opt", "alt": "opt", "\u{2325}": "opt",
        "shift": "shift", "\u{21E7}": "shift",
    ]

    private static let keyNames: [String: String] = [
        "delete": "delete", "backspace": "delete", "del": "delete", "\u{232B}": "delete", "\u{8}": "delete", "\u{7F}": "delete",
        "forwarddelete": "forwarddelete", "\u{2326}": "forwarddelete",
        "return": "return", "enter": "return", "\u{21A9}": "return", "\u{2305}": "return", "\r": "return", "\u{3}": "return",
        "escape": "escape", "esc": "escape", "\u{238B}": "escape",
        "tab": "tab", "\u{21E5}": "tab", "space": "space", "\u{2423}": "space",
        "plus": "plus", "minus": "minus", "+": "plus", "-": "minus",
    ]

    static func canonicalKey(_ raw: String) -> String? {
        let lowered = raw.lowercased()
        if let named = keyNames[lowered] ?? keyNames[raw] { return named }
        guard !lowered.isEmpty else { return nil }
        return lowered
    }

    private static let order = ["ctrl", "opt", "shift", "cmd"]

    /// `⌘⌫`, `Cmd+Backspace` and `command+delete` all become `cmd+delete`. `nil` when there is no key.
    public static func canonicalChord(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        var modifiers = Set<String>()
        var key: String?

        if text.contains("+") && text != "+" {
            var tokens = text.components(separatedBy: "+")
            if text.hasSuffix("+") {
                // "cmd++" means the plus key.
                tokens = Array(tokens.dropLast(2)) + ["plus"]
            }
            for token in tokens {
                let trimmed = token.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                if let modifier = modifierNames[trimmed.lowercased()] ?? modifierNames[trimmed] {
                    modifiers.insert(modifier)
                } else if key == nil {
                    key = canonicalKey(trimmed)
                } else {
                    return nil
                }
            }
        } else if text.unicodeScalars.contains(where: { modifierNames[String($0)] != nil }) {
            for scalar in text.unicodeScalars {
                if let modifier = modifierNames[String(scalar)] {
                    modifiers.insert(modifier)
                } else if key == nil {
                    key = canonicalKey(String(scalar))
                } else {
                    key = (key ?? "") + String(scalar).lowercased()
                }
            }
        } else {
            text = text.trimmingCharacters(in: .whitespaces)
            key = canonicalKey(text)
        }
        guard let key else { return nil }
        return (order.filter { modifiers.contains($0) } + [key]).joined(separator: "+")
    }

    private static func parts(of chord: String) -> (modifiers: Set<String>, key: String)? {
        guard let canonical = canonicalChord(chord) else { return nil }
        var tokens = canonical.components(separatedBy: "+")
        let key = tokens.removeLast()
        return (Set(tokens), key)
    }

    private static let navigationChords: Set<String> = [
        "cmd+tab", "cmd+`", "shift+cmd+tab", "cmd+0", "cmd+plus", "cmd+minus", "cmd+=", "cmd+-", "cmd+[", "cmd+]",
        "shift+cmd+[", "shift+cmd+]", "ctrl+cmd+f", "ctrl+tab", "ctrl+shift+tab", "pagedown", "pageup", "home", "end",
        "up", "down", "left", "right",
    ]

    public static func classifyShortcut(_ chord: String) -> AffordanceRisk {
        guard let (modifiers, key) = parts(of: chord) else {
            return AffordanceRisk(riskClass: .unknown, reasons: ["unreadable key chord"], cannotUndo: false)
        }
        let hasCommand = modifiers.contains("cmd")
        if hasCommand, key == "delete" || key == "forwarddelete" {
            return AffordanceRisk(riskClass: .delete, reasons: ["command-delete deletes"], cannotUndo: true)
        }
        if hasCommand, key == "return" {
            return AffordanceRisk(riskClass: .send, reasons: ["command-return sends"], cannotUndo: true)
        }
        if key == "d", modifiers == ["shift", "cmd"] {
            return AffordanceRisk(riskClass: .send, reasons: ["shift-command-D sends in mail apps"], cannotUndo: true)
        }
        if navigationChords.contains(canonicalChord(chord) ?? "") {
            return AffordanceRisk(riskClass: .navigation, reasons: ["navigation key"], cannotUndo: false)
        }
        return AffordanceRisk(riskClass: .edit, reasons: ["a key chord can type or change content"], cannotUndo: false)
    }

    // MARK: Other tiers

    public static func classifyFileOperation(_ operation: AffordanceFileOperation) -> AffordanceRisk {
        switch operation {
        case .reveal:
            return AffordanceRisk(riskClass: .navigation, reasons: ["reveals in Finder"], cannotUndo: false)
        case .open:
            return AffordanceRisk(riskClass: .edit, reasons: ["opening a file can launch an app"], cannotUndo: false)
        case .trash:
            return AffordanceRisk(riskClass: .delete, reasons: ["moves to Trash"], cannotUndo: false)
        case .move, .createFolder:
            return AffordanceRisk(riskClass: .edit, reasons: ["changes files"], cannotUndo: false)
        }
    }

    public static func classifyURL(_ string: String, source: AffordanceURLSource = .model) -> AffordanceRisk {
        if let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil {
            return AffordanceRisk(riskClass: .navigation, reasons: ["opens a web page"], cannotUndo: false)
        }
        return AffordanceRisk(riskClass: .unknown, reasons: ["not a plain web link"], cannotUndo: false)
    }

    public static func classifyUserShortcut(_ name: String) -> AffordanceRisk {
        AffordanceRisk(riskClass: .unknown, reasons: ["a Shortcut can do anything its author chose"], cannotUndo: true)
    }
}
