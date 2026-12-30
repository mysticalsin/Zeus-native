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
        if path.count == 3 {
            let middle = analyse(path[1]).folded
            guard safeViewSubmenus.contains(middle) else { return nil }
        }
        let tokens = Set(folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        let menu = analyse(top).folded
        let viewExact: Set<String> = [
            "zoom in", "zoom out", "actual size", "enter full screen", "exit full screen",
            "as icons", "as list", "as columns", "as gallery", "minimize", "zoom",
        ]
        let viewPrefixes = ["show ", "hide "]
        let navigationExact: Set<String> = ["back", "forward"]
        let navigationPrefixes = ["go to ", "select next", "select previous", "next ", "previous "]
        func isView() -> Bool {
            if viewExact.contains(folded) { return true }
            if viewPrefixes.contains(where: { folded.hasPrefix($0) }) {
                return !tokens.contains("key") && !tokens.contains("keys")
            }
            return false
        }
        func isNavigation() -> Bool {
            navigationExact.contains(folded) || navigationPrefixes.contains(where: { folded.hasPrefix($0) })
        }
        switch menu {
        case "view":
            return isView() ? .view : nil
        case "window":
            if isNavigation() { return .navigation }
            return isView() ? .view : nil
        case "go":
            return isNavigation() ? .navigation : nil
        default:
            return nil
        }
    }

    private static let safeViewSubmenus: Set<String> = [
        "sidebar", "toolbar", "tab bar", "status bar", "path bar", "sort by", "arrange by", "group by",
        "zoom", "text size", "layout", "appearance", "panes", "panels", "bars", "tabs", "view options",
    ]

    // MARK: Text analysis

    struct TextAnalysis {
        /// Lowercased, accent-folded, invisible characters removed, whitespace collapsed.
        var folded: String
        /// Letters and digits only, so "D.e.l.e.t.e" and "De lete" still match "delete".
        var compact: String
        var suspicious: Bool
        var danger: AffordanceRisk?
    }

    // Words are matched as letters-only substrings ("D.e.l.e.t.e" still matches), so each list holds the long,
    // distinctive words. A short or common word that would match inside ordinary titles ("bin" in "Combine",
    // "order" in "Borders") goes in the matching `...Tokens` list and counts only as a whole word.
    private static let payWords = [
        "pay", "purchase", "buy", "checkout", "subscribe", "donate",
        // French, Spanish, German, Portuguese, Italian
        "acheter", "achat", "paiement", "commander", "souscrire", "abonner", "comprar", "comprare", "suscribir", "donar", "pagar",
        "pagamento", "pagare", "bezahl", "kaufen", "bestellen", "abonnieren", "spenden", "acquista", "assinar", "encomendar",
        "ordinare",
    ]
    private static let payTokens = ["order", "commande", "pedido", "pedir", "paga", "pago", "compra", "doar"]
    private static let deleteWords = [
        "delete", "erase", "remove", "trash", "discard", "destroy", "wipe", "empty", "clear", "reset", "uninstall", "shred", "format",
        "supprimer", "effacer", "corbeille", "poubelle", "eliminar", "borrar", "vaciar", "papelera", "loschen", "entfernen",
        "entleeren", "papierkorb", "verwerfen", "zurucksetzen", "excluir", "apagar", "remover", "esvaziar", "lixeira", "cancella",
        "rimuovi", "svuota", "cestino", "descartar", "scartare", "restablecer", "reinitialiser",
    ]
    private static let deleteTokens = ["bin", "vider", "elimina", "leeren"]
    /// Ending the app or going back to the last saved version loses unsaved work, so both are rated as deleting.
    private static let quitRevertWords = [
        "revert", "revenir", "quitter", "salir", "beenden", "ripristina",
    ]
    private static let quitRevertTokens = ["quit", "sair", "esci"]
    private static let sendWords = [
        "send", "submit", "post", "publish", "share", "upload", "confirm", "approve", "accept", "authorize", "allow",
        "agree", "invite", "transmit", "deliver", "tweet", "email",
        "envoyer", "publier", "partager", "valider", "confirmer", "accepter", "autoriser", "inviter", "soumettre", "enviar",
        "publicar", "compartir", "compartilhar", "confirmar", "aceptar", "aceitar", "autorizar", "invitar", "convidar", "aprobar",
        "aprovar", "senden", "versenden", "offentlichen", "bestatigen", "akzeptieren", "einladen", "hochladen", "freigeben",
        "genehmigen", "invia", "pubblica", "condividi", "conferma", "accetta", "autorizza", "invita", "approva",
    ]
    private static let sendTokens = ["teilen", "posten"]
    private static let credentialWords = [
        "password", "passcode", "passphrase", "signin", "login", "logout", "signout", "credential", "keychain", "token", "secret",
        "apikey", "privatekey", "sshkey", "recoverykey", "passkey", "secretkey", "accesskey", "authcode", "totp", "seedphrase", "mnemonic", "cookie",
    ]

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
        let tokens = Set(folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        func matches(_ words: [String], _ wholeWords: [String]) -> Bool {
            words.contains(where: { compact.contains($0) }) || wholeWords.contains(where: { tokens.contains($0) })
        }
        if matches(payWords, payTokens) { note(.pay, "mentions paying or buying", cannotUndo: true) }
        if matches(deleteWords, deleteTokens) { note(.delete, "mentions deleting", cannotUndo: true) }
        if matches(quitRevertWords, quitRevertTokens) { note(.delete, "quits the app or reverts changes", cannotUndo: true) }
        if matches(sendWords, sendTokens) { note(.send, "mentions sending or submitting", cannotUndo: true) }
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

    /// `⌘⌫`, `⌘Backspace`, `Cmd+Backspace` and `command+delete` all become `cmd+delete`. `nil` when there is no key.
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
            var rawKey = ""
            for scalar in text.unicodeScalars {
                if let modifier = modifierNames[String(scalar)] {
                    modifiers.insert(modifier)
                } else if scalar != " " && scalar != "\t" {
                    rawKey.unicodeScalars.append(scalar)
                }
            }
            key = rawKey.isEmpty ? nil : canonicalKey(rawKey)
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
        if key == "delete" || key == "forwarddelete" {
            return AffordanceRisk(riskClass: .delete, reasons: ["delete removes content"], cannotUndo: true)
        }
        if hasCommand, key == "q", modifiers == ["cmd"] || modifiers == ["shift", "cmd"] || modifiers == ["opt", "cmd"] {
            return AffordanceRisk(riskClass: .delete, reasons: ["quits the app or logs out"], cannotUndo: true)
        }
        if key == "escape", modifiers == ["opt", "cmd"] || modifiers == ["opt", "shift", "cmd"] {
            return AffordanceRisk(riskClass: .delete, reasons: ["force-quits an app"], cannotUndo: true)
        }
        if hasCommand, key == "return" {
            return AffordanceRisk(riskClass: .send, reasons: ["command-return sends"], cannotUndo: true)
        }
        if key == "return", modifiers.isEmpty || modifiers == ["shift"] {
            return AffordanceRisk(riskClass: .send, reasons: ["return submits forms or runs commands"], cannotUndo: true)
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

    /// Text typed into an app: at least an edit. A line break or Numpad Enter (`\u{0003}`) presses Return,
    /// which can submit a form or run a line in a terminal, so text that carries one is rated as sending.
    public static func classifyTypedText(_ text: String) -> AffordanceRisk {
        if text.contains(where: { $0.isNewline }) || text.unicodeScalars.contains("\u{0003}") {
            return AffordanceRisk(riskClass: .send, reasons: ["typed text contains a line break, which presses Return"], cannotUndo: true)
        }
        return AffordanceRisk(riskClass: .edit, reasons: ["types text"], cannotUndo: false)
    }

    private static let executableExtensions: Set<String> = [
        "command", "sh", "zsh", "bash", "csh", "ksh", "scpt", "scptd", "applescript", "app", "pkg", "mpkg", "dmg",
        "webloc", "inetloc", "workflow", "terminal", "action", "jar", "py", "rb", "pl", "osa", "osax", "mobileconfig",
    ]

    /// True when opening this path through LaunchServices / Finder can execute a script, app bundle, installer
    /// or internet location shortcut rather than simply viewing a document.
    public static func isExecutableFilePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmed.isEmpty else { return false }
        let ext = (trimmed as NSString).pathExtension.lowercased()
        return executableExtensions.contains(ext)
    }

    public static func classifyFileOperation(_ operation: AffordanceFileOperation) -> AffordanceRisk {
        switch operation {
        case .reveal:
            return AffordanceRisk(riskClass: .navigation, reasons: ["reveals in Finder"], cannotUndo: false)
        case .open(let path):
            if isExecutableFilePath(path) {
                return AffordanceRisk(riskClass: .script, reasons: ["opening this file can run a script or program"], cannotUndo: true)
            }
            return AffordanceRisk(riskClass: .edit, reasons: ["opening a file can launch an app"], cannotUndo: false)
        case .trash:
            return AffordanceRisk(riskClass: .delete, reasons: ["moves to Trash"], cannotUndo: false)
        case .move, .createFolder:
            return AffordanceRisk(riskClass: .edit, reasons: ["changes files"], cannotUndo: false)
        }
    }

    /// Parses POSIX/inet_aton IPv4 literals including shorthand (`127.1`), octal (`0177.0.0.1`), hex (`0x7f000001`),
    /// and decimal integer forms (`2130706433`). Returns nil for hostnames with alphabetic TLDs.
    private static func parsePOSIXIPv4(_ host: String) -> UInt32? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var values: [UInt64] = []
        values.reserveCapacity(parts.count)
        for part in parts {
            guard !part.isEmpty else { return nil }
            let parsed: UInt64?
            if part.hasPrefix("0x") {
                let digits = part.dropFirst(2)
                parsed = !digits.isEmpty && digits.allSatisfy(\.isHexDigit) ? UInt64(digits, radix: 16) : nil
            } else if part.count > 1, part.hasPrefix("0") {
                parsed = part.allSatisfy({ ("0"..."7").contains($0) }) ? UInt64(part, radix: 8) : nil
            } else {
                parsed = part.allSatisfy(\.isNumber) ? UInt64(part, radix: 10) : nil
            }
            guard let value = parsed else { return nil }
            values.append(value)
        }
        switch values.count {
        case 1:
            guard values[0] <= 0xFFFF_FFFF else { return nil }
            return UInt32(values[0])
        case 2:
            guard values[0] <= 0xFF, values[1] <= 0xFF_FFFF else { return nil }
            return UInt32((values[0] << 24) | values[1])
        case 3:
            guard values[0] <= 0xFF, values[1] <= 0xFF, values[2] <= 0xFFFF else { return nil }
            return UInt32((values[0] << 24) | (values[1] << 16) | values[2])
        case 4:
            guard values.allSatisfy({ $0 <= 0xFF }) else { return nil }
            return UInt32((values[0] << 24) | (values[1] << 16) | (values[2] << 8) | values[3])
        default:
            return nil
        }
    }

    private static func isPrivateIPv4(_ ip: UInt32) -> Bool {
        let a = (ip >> 24) & 0xFF
        let b = (ip >> 16) & 0xFF
        if a == 127 || a == 10 || a == 0 { return true }
        if a == 169 && b == 254 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        if a == 100 && (64...127).contains(b) { return true }
        return false
    }

    /// True when a host targets loopback, link-local, RFC 1918 private space, or `.local` mDNS.
    static func isLocalOrPrivateHost(_ rawHost: String) -> Bool {
        var host = rawHost.lowercased()
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if let zone = host.firstIndex(of: "%") { host = String(host[..<zone]) }
        if host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty else { return true }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host == "::1" || host == "::" || host == "0.0.0.0" {
            return true
        }
        if host.contains(":") {
            if host.hasPrefix("::ffff:") || host.hasPrefix("0:0:0:0:0:ffff:") { return true }
            let groups = host.split(separator: ":", omittingEmptySubsequences: true)
            if let first = groups.first, let hextet = UInt16(first, radix: 16), !host.hasPrefix(":") {
                // Link-local fe80::/10 and unique-local fc00::/7.
                if (hextet & 0xFFC0) == 0xFE80 || (hextet & 0xFE00) == 0xFC00 { return true }
            }
            // Uncompressed or padded IPv6 loopback (`0:0:0:0:0:0:0:1`) and unspecified (`0:0:0:0:0:0:0:0`).
            let parsedGroups = groups.compactMap { UInt16($0, radix: 16) }
            if parsedGroups.count == groups.count, !parsedGroups.isEmpty {
                let allZero = parsedGroups.allSatisfy { $0 == 0 }
                let loopback = parsedGroups.dropLast().allSatisfy { $0 == 0 } && parsedGroups.last == 1
                if allZero || loopback { return true }
            }
            return false
        }
        if let ipv4 = parsePOSIXIPv4(host) {
            return isPrivateIPv4(ipv4)
        }
        return false
    }

    /// A web address the model wrote is reviewed: opening it sends a request, and its query string is a channel
    /// for data. Only a public, non-credentialed link read verbatim from the current screen's Accessibility tree
    /// skips the card.
    public static func classifyURL(_ string: String, source: AffordanceURLSource = .model) -> AffordanceRisk {
        if let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
           let host = url.host, !host.isEmpty {
            if url.user != nil || url.password != nil || isLocalOrPrivateHost(host) {
                return AffordanceRisk(riskClass: .send, reasons: ["opens a local, private or credentialed address"], cannotUndo: true)
            }
            if source == .screenLink {
                return AffordanceRisk(riskClass: .navigation, reasons: ["opens a link that is on the screen"], cannotUndo: false)
            }
            return AffordanceRisk(riskClass: .send, reasons: ["opens a web address the model wrote; its query can carry data out"], cannotUndo: true)
        }
        return AffordanceRisk(riskClass: .unknown, reasons: ["not a plain web link"], cannotUndo: false)
    }

    public static func classifyUserShortcut(_ name: String) -> AffordanceRisk {
        AffordanceRisk(riskClass: .unknown, reasons: ["a Shortcut can do anything its author chose"], cannotUndo: true)
    }
}
