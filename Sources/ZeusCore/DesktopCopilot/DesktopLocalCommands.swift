import Foundation

/// Closed-list language catalog, Whisper code mapping, language instructions,
/// and exact 67-locale offline quick-command lookup
/// (adapted from saadkamal/opensky languages.js, commands.js, shortcuts.js, conversation.js, MIT License).
public enum DesktopLanguageCatalog {
    public struct LanguageOption: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let supportsWhisper: Bool

        public init(id: String, label: String, supportsWhisper: Bool) {
            self.id = id
            self.label = label
            self.supportsWhisper = supportsWhisper
        }
    }

    public static let whisperCodes: Set<String> = Set("""
    af am ar as az ba be bg bn bo br bs ca cs cy da de el en es et eu fa fi fr gl
    gu ha haw he hi hr ht hu hy id is it ja jw ka kk km kn ko la lb ln lo lt lv
    mg mi mk ml mn mr ms mt my ne nl nn no oc pa pl ps pt ro ru sa sd si sk sl
    sn so sq sr su sv sw ta te tg th tk tl tr tt uk ur uz vi yi yo zh fo
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let otherCodes: Set<String> = Set("""
    ab ace ak ast awa az-Arab bal ban bem bho bm brx ckb co cv
    doi dyo dv dz ee eo ff fil fon fy ga gd gom gsw hil hmn ig ilo jv kab kam kg
    ki kok kr ks ku ky lg lu lua luo mai mni mos nd nds new nso ny om or os pcm
    raj rn rw sat sc scn se sg ss st syr ti tn ts ug ve wal wo xh yue za zgh zu
    zh-Hans zh-Hant pt-BR pt-PT sr-Latn pa-Arab nb
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let writingSystems: [String: String] = [
        "zh-Hans": "Simplified Chinese",
        "zh-Hant": "Traditional Chinese",
        "sr-Latn": "Serbian (Latin)",
        "pa-Arab": "Punjabi (Shahmukhi)",
        "az-Arab": "Azerbaijani (Arabic script)",
    ]

    private static let aliases: [String: String] = [
        "fil": "tl",
        "jv": "jw",
        "nb": "no",
    ]

    public static let supportedCodes: Set<String> = {
        var set = whisperCodes.union(otherCodes)
        set.remove("tl")
        set.remove("jw")
        set.remove("no")
        return set
    }()

    /// Curated top languages for compact UI pickers (while all `supportedCodes` remain accepted).
    public static let pickerOptions: [LanguageOption] = {
        let featured = [
            "auto", "en", "es", "fr", "de", "pt-BR", "pt-PT", "it", "nl",
            "ar", "zh-Hans", "zh-Hant", "ja", "ko", "hi", "bn", "ru",
            "uk", "pl", "tr", "vi", "th", "id", "sw", "he", "fa", "sv", "nb", "da", "fi", "cs", "el", "ro",
        ]
        return featured.map { code in
            if code == "auto" {
                return LanguageOption(id: "auto", label: "Automatic", supportsWhisper: true)
            }
            return LanguageOption(id: code, label: displayName(for: code), supportsWhisper: whisperLanguage(code) != nil)
        }
    }()

    public static func displayName(for code: String) -> String {
        if code == "auto" { return "Automatic" }
        if let custom = writingSystems[code] { return custom }
        return Locale(identifier: "en_US").localizedString(forIdentifier: code)
            ?? Locale(identifier: "en_US").localizedString(forLanguageCode: code)
            ?? code
    }

    public static func languageCode(_ raw: String?) -> String {
        guard let raw, supportedCodes.contains(raw) else { return "auto" }
        return raw
    }

    public static func whisperLanguage(_ raw: String?) -> String? {
        let id = languageCode(raw)
        if id == "auto" { return "auto" }
        let base = id.split(separator: "-").first.map(String.init) ?? id
        let token = aliases[base] ?? base
        return whisperCodes.contains(token) ? token : nil
    }

    public static func languageInstructions(_ raw: String?) -> String {
        let id = languageCode(raw)
        let rule: String
        if id == "auto" {
            rule = "Reply in the language of the latest spoken or typed request, regardless of the screen language."
        } else {
            let name = displayName(for: id)
            rule = "Expect spoken and typed requests in \(name) and reply in \(name)."
        }
        return rule + " Honor explicit language requests. Preserve literal text, names and UI labels. Keep tool names, parameters, app IDs and shortcut keys unchanged."
    }

    private enum QuickKind: Sendable {
        case up, down, calculator, browser
    }

    private struct ShortcutEntry: Sendable {
        let kind: QuickKind
        var languages: Set<String>
    }

    private static let arabicDiacriticsRegex = DesktopSendableRegex(#"[\u064B-\u0652\u0640]"#)
    private static let trailingPunctRegex = DesktopSendableRegex(#"[。.!！?？؟۔।።]+$"#)

    private static func phraseID(_ id: String) -> String? {
        if phraseCodes.contains(id) { return id }
        if id == "zh-Hans" { return "zh" }
        if id == "pt-PT" { return "pt" }
        return nil
    }

    private static func shortcutLanguage(_ id: String) -> String? {
        if id == "zh-Hant" { return "zh" }
        return phraseID(id)
    }

    private static let phraseCodes: Set<String> = Set(DesktopPhrasebookData.rows.map(\.code))

    public static func normalize(_ text: String) -> String {
        var s = text.precomposedStringWithCanonicalMapping
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
        let fullRange = NSRange(s.startIndex..., in: s)
        s = arabicDiacriticsRegex.stringByReplacingMatches(in: s, range: fullRange, withTemplate: "")
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let trimmedRange = NSRange(s.startIndex..., in: s)
        s = trailingPunctRegex.stringByReplacingMatches(in: s, range: trimmedRange, withTemplate: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let shortcutTable: [String: ShortcutEntry] = {
        var map: [String: ShortcutEntry] = [:]
        for row in DesktopPhrasebookData.rows {
            let lang = shortcutLanguage(row.code) ?? row.code
            let pairs: [(QuickKind, [String])] = [
                (.down, row.down),
                (.up, row.up),
                (.calculator, row.calculator),
                (.browser, row.browser),
            ]
            for (kind, phrases) in pairs {
                for phrase in phrases {
                    let key = normalize(phrase)
                    guard !key.isEmpty else { continue }
                    if var existing = map[key] {
                        if existing.kind == kind {
                            existing.languages.insert(lang)
                            map[key] = existing
                        }
                    } else {
                        map[key] = ShortcutEntry(kind: kind, languages: [lang])
                    }
                }
            }
        }
        return map
    }()

    /// Exact offline multilingual match for scroll down/up, open calculator, or open browser.
    public static func quickCommand(_ text: String, language: String = "auto") -> DesktopActionStep? {
        let key = normalize(text)
        guard let hit = shortcutTable[key] else { return nil }
        let id = languageCode(language)
        if id != "auto" {
            let targetLang = shortcutLanguage(id) ?? id
            guard hit.languages.contains(targetLang) || hit.languages.contains("en") else { return nil }
        }
        switch hit.kind {
        case .up: return DesktopActionStep(action: .scroll, dy: -600)
        case .down: return DesktopActionStep(action: .scroll, dy: 600)
        case .calculator: return DesktopActionStep(action: .open, text: "calculator")
        case .browser: return DesktopActionStep(action: .open, text: "browser")
        }
    }
}

/// Deterministic, zero-latency local desktop command parser (0 screenshots, 0 LLM calls).
public enum DesktopLocalCommandParser {
    private static let wakePrefixRegex = DesktopSendableRegex(
        #"^(?:(?:hey,? )?(?:open ?sky|zeus),? )"#
    )
    private static let politePrefixRegex = DesktopSendableRegex(#"^(?:can you |could you )"#)
    private static let pleasePrefixRegex = DesktopSendableRegex(#"^please,? "#)
    private static let pleaseSuffixRegex = DesktopSendableRegex(#",? please$"#)
    private static let trailingPunctRegex = DesktopSendableRegex(#"[.!?]+$"#)

    private static let openRegex = DesktopSendableRegex(#"^open (?:(?:my|the) )?([a-z]+)( folder)?$"#)
    private static let relativeTabRegex = DesktopSendableRegex(#"^(?:go|switch) to (?:the )?((?:next|previous|last) tab)$"#)
    private static let numberedTabRegex = DesktopSendableRegex(#"^(?:go to |switch to )?tab ([1-9])$"#)
    private static let arrowKeyRegex = DesktopSendableRegex(#"^press (?:the )?(left|right|up|down) arrow(?: key)?$"#)
    private static let scrollRegex = DesktopSendableRegex(#"^scroll (up|down)(?: (a (?:little(?: bit)?|bit)(?: more)?|more|again|\d+))?$"#)
    private static let clickModifierRegex = DesktopSendableRegex(#"^(?:right|double)[ -]click$"#)
    private static let screenshotRegex = DesktopSendableRegex(#"^(?:take a |copy a )?screenshot$"#)
    private static let recordRegex = DesktopSendableRegex(#"^record (\d+)(?: seconds?)?$"#)

    private static let macNavigationKeys: [String: String] = [
        "go back": "primary+[",
        "go forward": "primary+]",
        "switch apps": "primary+tab",
        "scroll to the top": "primary+up",
        "scroll to the bottom": "primary+down",
        "start of line": "primary+left",
        "end of line": "primary+right",
        "select to the start of the line": "primary+shift+left",
        "select to the end of the line": "primary+shift+right",
        "select previous word": "alt+shift+left",
        "select next word": "alt+shift+right",
    ]

    private static let sharedKeys: [String: String] = [
        "new tab": "primary+t",
        "open a new tab": "primary+t",
        "open new tab": "primary+t",
        "next tab": "ctrl+tab",
        "previous tab": "ctrl+shift+tab",
        "last tab": "primary+9",
        "reopen closed tab": "primary+shift+t",
        "reopen the last tab": "primary+shift+t",
        "address bar": "primary+l",
        "select the address bar": "primary+l",
        "focus the address bar": "primary+l",
        "find on page": "primary+f",
        "find on this page": "primary+f",
        "zoom in": "primary+=",
        "zoom out": "primary+-",
        "reset zoom": "primary+0",
        "actual size": "primary+0",
        "page down": "pagedown",
        "page up": "pageup",
        "select all": "primary+a",
        "copy selection": "primary+c",
        "copy the selection": "primary+c",
        "copy selected text": "primary+c",
        "bold the selection": "primary+b",
        "bold selected text": "primary+b",
        "italicize the selection": "primary+i",
        "italicize selected text": "primary+i",
        "underline the selection": "primary+u",
        "underline selected text": "primary+u",
    ]

    private static let voiceNavigationPressRegex = DesktopSendableRegex(
        #"^(?:primary\+[0-9tfl=\-\[\]]|ctrl\+(?:shift\+)?tab|pageup|pagedown)$"#,
        options: [.caseInsensitive]
    )

    /// Strips wake prefixes ("Hey Zeus", "Hey Opensky"), polite framing ("can you", "please"), and trailing punctuation.
    public static func spoken(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = replaceFirst(trailingPunctRegex, in: s)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        s = replaceFirst(wakePrefixRegex, in: s)
        s = replaceFirst(politePrefixRegex, in: s)
        s = replaceFirst(pleasePrefixRegex, in: s)
        s = replaceFirst(pleaseSuffixRegex, in: s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses one local desktop command. Returns nil if the phrase should go to a model.
    public static func parse(_ input: String, language: String = "auto") -> DesktopActionStep? {
        let leadingTrimmed = String(input.drop(while: \.isWhitespace))
        if leadingTrimmed.count > 5,
           leadingTrimmed.prefix(5).lowercased() == "type " {
            let body = String(leadingTrimmed.dropFirst(5))
            if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return DesktopActionStep(action: .type, text: body)
            }
        }
        let fullTrimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if fullTrimmed.count > 6,
           fullTrimmed.prefix(6).lowercased() == "label " {
            let body = String(fullTrimmed.dropFirst(6))
            if !body.isEmpty {
                return DesktopActionStep(action: .label, x: 500, y: 400, text: body)
            }
        }

        let text = spoken(input)
        if !text.isEmpty {
            if let openMatch = firstMatch(openRegex, in: text),
               let nameRange = Range(openMatch.range(at: 1), in: text) {
                let name = String(text[nameRange])
                let hasFolderWord = openMatch.range(at: 2).location != NSNotFound
                if DesktopAppCatalog.isFolder(name) || (!hasFolderWord && DesktopAppCatalog.macPrograms[name] != nil) {
                    return DesktopActionStep(action: .open, text: name)
                }
            }
            if let step = shortcut(text) {
                return step
            }
        }

        // Preserve punctuation chords (`press primary+.`) before falling back to `spoken`.
        for candidate in [fullTrimmed, text] {
            if candidate.count > 6, candidate.prefix(6).lowercased() == "press " {
                let chord = String(candidate.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
                if DesktopChordValidator.isValid(chord) {
                    return DesktopActionStep(action: .press, text: chord)
                }
            }
        }

        if text == "click" {
            return DesktopActionStep(action: .click)
        }

        if let recordMatch = firstMatch(recordRegex, in: text),
           let secRange = Range(recordMatch.range(at: 1), in: text),
           let sec = Int(text[secRange]) {
            return DesktopActionStep(action: .record, seconds: sec)
        }

        return DesktopLanguageCatalog.quickCommand(input, language: language)
    }

    /// True when a local step is safe to run immediately on spoken voice turns without review
    /// (matches OpenSky's local voice navigation policy: scroll, allowlisted app/folder open, or safe navigation chord).
    public static func isInstantSafeVoiceStep(_ step: DesktopActionStep) -> Bool {
        switch step.action {
        case .scroll, .open, .label:
            return true
        case .press:
            guard let chord = step.text else { return false }
            if DesktopActionGuardPolicy.isSafeKey(chord) { return true }
            let range = NSRange(chord.startIndex..., in: chord)
            return voiceNavigationPressRegex.firstMatch(in: chord, range: range) != nil
        default:
            return false
        }
    }

    private static func shortcut(_ text: String) -> DesktopActionStep? {
        if let chord = macNavigationKeys[text] {
            return DesktopActionStep(action: .press, text: chord)
        }
        if let chord = sharedKeys[text] {
            return DesktopActionStep(action: .press, text: chord)
        }
        if let rel = firstMatch(relativeTabRegex, in: text),
           let group = Range(rel.range(at: 1), in: text),
           let chord = sharedKeys[String(text[group])] {
            return DesktopActionStep(action: .press, text: chord)
        }
        if let tab = firstMatch(numberedTabRegex, in: text),
           let numRange = Range(tab.range(at: 1), in: text) {
            return DesktopActionStep(action: .press, text: "primary+\(text[numRange])")
        }
        if let arrow = firstMatch(arrowKeyRegex, in: text),
           let dirRange = Range(arrow.range(at: 1), in: text) {
            return DesktopActionStep(action: .press, text: String(text[dirRange]))
        }
        if let scroll = firstMatch(scrollRegex, in: text),
           let dirRange = Range(scroll.range(at: 1), in: text) {
            let direction = String(text[dirRange])
            let amount: String? = {
                let r = scroll.range(at: 2)
                guard r.location != NSNotFound, let sr = Range(r, in: text) else { return nil }
                return String(text[sr])
            }()
            let magnitude: Int
            if let amount {
                if amount.hasPrefix("a ") {
                    magnitude = 200
                } else if amount == "more" || amount == "again" {
                    magnitude = 600
                } else if let numeric = Int(amount) {
                    magnitude = numeric
                } else {
                    return nil
                }
            } else {
                magnitude = 600
            }
            return DesktopActionStep(action: .scroll, dy: direction == "up" ? -magnitude : magnitude)
        }
        if firstMatch(clickModifierRegex, in: text) != nil {
            return DesktopActionStep(action: text.hasPrefix("right") ? .rightClick : .doubleClick)
        }
        if firstMatch(screenshotRegex, in: text) != nil {
            return DesktopActionStep(action: .copyRegion, x: 0, y: 0, w: 1000, h: 1000)
        }
        return nil
    }

    private static func replaceFirst(_ regex: DesktopSendableRegex, in text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else {
            return text
        }
        var copy = text
        copy.removeSubrange(swiftRange)
        return copy
    }

    private static func firstMatch(_ regex: DesktopSendableRegex, in text: String) -> NSTextCheckingResult? {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    }
}

/// Stateful local command matcher tracking the 15-second scroll repeat window
/// ("a little more", "a bit more", "scroll a little more", and Chinese equivalents).
public struct DesktopLocalCommandSession: Equatable, Sendable {
    public static let repeatWindowMs: Double = 15_000

    private struct PreviousScroll: Equatable, Sendable {
        let atMs: Double
        let direction: Int // +1 down, -1 up
    }

    private var previous: PreviousScroll?

    private static let englishRepeatRegex = DesktopSendableRegex(
        #"^(?:a little more|a bit more|scroll a little more)$"#
    )
    private static let chineseRepeatRegex = DesktopSendableRegex(
        #"^(?:再滚动一点|再滾動一點|再捲動一點)[。！？.!?]?$"#
    )

    public init() {}

    public mutating func reset() {
        previous = nil
    }

    /// Matches a short follow-up scroll (within 15 s of a completed local scroll) or any local command.
    /// Always clears prior scroll state up front; call `recordCompleted(_:atMs:)` only after the local scroll runs.
    public mutating func match(_ input: String, language: String = "auto", nowMs: Double) -> DesktopActionStep? {
        let prior = previous
        previous = nil
        if let prior, nowMs - prior.atMs < Self.repeatWindowMs {
            let spokenText = DesktopLocalCommandParser.spoken(input)
            let enRange = NSRange(spokenText.startIndex..., in: spokenText)
            let isEnglishRepeat = Self.englishRepeatRegex.firstMatch(in: spokenText, range: enRange) != nil
            let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
            let zhRange = NSRange(trimmed.startIndex..., in: trimmed)
            let isChineseRepeat = ["auto", "zh", "zh-Hans", "zh-Hant"].contains(language)
                && Self.chineseRepeatRegex.firstMatch(in: trimmed, range: zhRange) != nil
            if isEnglishRepeat || isChineseRepeat {
                return DesktopActionStep(action: .scroll, dy: prior.direction * 200)
            }
        }
        return DesktopLocalCommandParser.parse(input, language: language)
    }

    public mutating func recordCompleted(_ step: DesktopActionStep, atMs: Double) {
        if step.action == .scroll, let dy = step.dy, dy != 0 {
            previous = PreviousScroll(atMs: atMs, direction: dy > 0 ? 1 : -1)
        }
    }
}

/// Detects meta-conversation follow-ups and user corrections so a fresh desktop screenshot
/// does not drown out a clarification of the previous answer (adapted from OpenSky `conversation.js`).
public enum DesktopConversationRouter {
    private static let followUpRegexes: [DesktopSendableRegex] = [
        #"^(?:what|which (?:one|option|name)) did (?:i|you|we) (?:just |originally )?(?:say|ask|mean|mention|choose|pick|recommend|call|decide|discuss)\b"#,
        #"^what (?:was|were) (?:my|your|our) (?:last|previous|original|first) (?:answer|question|message|choice)\b"#,
        #"^(?:what were we (?:talking about|discussing)|do you remember what (?:i|we) (?:said|asked|discussed))\b"#,
        #"^(?:can you )?(?:repeat|rephrase|explain|summarize) (?:that answer|your (?:last |previous )?(?:answer|reply)|our conversation)\b"#,
        #"^(?:(?:no|actually|sorry)[, ]+)?(?:i (?:meant|was (?:asking|talking) about|had that backwards)|that(?:'s| is) not what i (?:meant|asked)|you misunderstood (?:me|my question))\b"#,
        #"^why (?:did you |do you (?:keep )?)(?:misunderstand|misread) (?:me|my question)\b"#,
    ].map { DesktopSendableRegex($0) }

    private static let visualRegex = DesktopSendableRegex(
        #"\b(?:screen|screenshot|display|visible|selected|highlighted|window|tab|page|link|button|dialog|menu|field|panel|cursor|icon|sidebar|error|heading|document|image|on the (?:left|right))\b"#
    )

    private static let actionRegex = DesktopSendableRegex(
        #"\b(?:click|press|select|open|close|launch|switch|scroll|type|copy|paste|move|drag|search|show|point|read|send|save|delete|run|play|do it|do that|try again|go to|bring up|navigate|take me|fill in)\b"#
    )

    public static func isConversationOnlyFollowUp(_ text: String, hasHistory: Bool) -> Bool {
        guard hasHistory else { return false }
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !normalized.isEmpty else { return false }
        let range = NSRange(normalized.startIndex..., in: normalized)
        if visualRegex.firstMatch(in: normalized, range: range) != nil { return false }
        if actionRegex.firstMatch(in: normalized, range: range) != nil { return false }
        return followUpRegexes.contains { $0.firstMatch(in: normalized, range: range) != nil }
    }
}
