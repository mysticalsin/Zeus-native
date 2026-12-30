import Foundation

/// Things a model-written AppleScript can do that the user must see named on the review card before the
/// script may run. A script that does one of these without the card naming it is refused in code.
public enum ScriptCapability: String, CaseIterable, Codable, Sendable {
    /// `do shell script`, raw `sysoexec` events, Terminal `do script`.
    case shellScript
    /// `keystroke` / `key code` through System Events: it types wherever focus is, including a password field.
    case systemEventsKeystroke
    /// Keychain, password managers, key and credential files.
    case credentialAccess
    /// `run script`, `load script`, raw `«event»` codes, the Objective-C bridge, page JavaScript: ways to run
    /// code this check cannot read.
    case scriptIndirection
    /// `open location`: opening a web address sends a request whose address can carry data out.
    case opensWebAddress

    /// The words the review card uses for it.
    public var plainWords: String {
        switch self {
        case .shellScript: "runs shell commands on your Mac"
        case .systemEventsKeystroke: "types keys, clicks or sets values in whatever app it drives"
        case .credentialAccess: "touches passwords, keys or the keychain"
        case .scriptIndirection: "runs other code that cannot be checked here"
        case .opensWebAddress: "opens web addresses, and an address can carry your data out"
        }
    }
}

/// An application a script addresses.
public enum ScriptTarget: Equatable, Sendable {
    case named(String)
    case bundleID(String)
}

/// The applications a script addresses, and whether any of them is named in a way the check cannot read
/// (a variable, an expression, a concatenation).
public struct ScriptTargetAnalysis: Equatable, Sendable {
    public let targets: [ScriptTarget]
    public let hasNonLiteralTarget: Bool
}

/// The static check. It is deliberately conservative: it reads the script text twice, once as written and once
/// with comments removed, folds whitespace, line continuations, invisible characters and look-alike letters,
/// and flags a phrase even inside a string. Everything found in either reading counts. A false positive costs
/// one explicit line on the review card; a false negative would run something unreviewed.
///
/// This is a reading aid for the card, not a sandbox: the card shows the full source and the token is bound to
/// its exact hash, so a reading this check gets wrong still runs only what the user was shown.
public enum ScriptPolicy {
    public static func detect(source: String) -> Set<ScriptCapability> {
        var found = Set<ScriptCapability>()
        for reading in [source, stripComments(source)] { found.formUnion(detect(normalisedText: normalised(reading))) }
        return found
    }

    private static func detect(normalisedText text: String) -> Set<ScriptCapability> {
        var found = Set<ScriptCapability>()
        // A phrase is also looked for with the spaces taken out, so "do ( * x * ) shell script" and
        // "do shell\u{2003}script" cannot slip between the words.
        let squeezed = text.replacingOccurrences(of: " ", with: "")
        func contains(_ phrases: [String]) -> Bool {
            phrases.contains { text.contains($0) || (squeezed.contains($0.replacingOccurrences(of: " ", with: ""))) }
        }

        if contains(["do shell script", "sysoexec", "do script", "write text"]) { found.insert(.shellScript) }
        if contains(["keystroke", "key code", "key down", "key up"]) { found.insert(.systemEventsKeystroke) }
        // System Events can also drive another app's controls without typing: clicks, value writes, actions,
        // login items, disk items or reading the UI tree.
        if contains(["system events", "com.apple.systemevents"]),
           contains([
               "click", "set value", "set the value", "set its value", "'s value", "perform action", "perform",
               "select", "pick", "entire contents", "login item", "disk item", "delete",
           ]) {
            found.insert(.systemEventsKeystroke)
        }
        if contains([
            "keychain", "security find", "find-generic-password", "find-internet-password", "credential", "1password",
            "bitwarden", "lastpass", "dashlane", "keepass", "enpass", "nordpass", "keeper", "protonpass",
            "secitem", "ksecclass", "com.apple.passwords", "application \"passwords\"", "application id \"com.apple.passwords\"",
            "axsecuretextfield", "secure text field", "id_rsa", ".ssh/", ".aws/", ".netrc",
            ".git-credentials", ".npmrc", ".kube/config", ".pypirc", ".docker/config",
            "the clipboard", "clipboard info",
        ]) { found.insert(.credentialAccess) }
        if contains([
            "run script", "load script", "store script", "use script", "use framework", "current application",
            "javascript", "osascript", "\u{00AB}event", "\u{00AB} event", "<<event", "perform selector",
            "run shortcut",
        ]) || (contains(["open for access"]) && contains(["write"])) {
            found.insert(.scriptIndirection)
        }
        // `open location`, setting a document/tab URL (including possessive `'s URL` / `its URL` / `the URL`),
        // a `URL:` property, or sending through Mail/Messages can carry data out.
        if contains(["open location", "url of", "'s url", "its url"])
            || text.range(of: #"\burl\s*:"#, options: .regularExpression) != nil
            || text.range(of: #"(?:'s|\bits|\bthe)\s+url\b"#, options: .regularExpression) != nil {
            found.insert(.opensWebAddress)
        }
        if contains([
            "application \"mail\"", "app \"mail\"", "com.apple.mail",
            "application \"messages\"", "app \"messages\"", "com.apple.mobilesms", "com.apple.ichat",
        ]),
           text.range(of: #"\bsend\b"#, options: .regularExpression) != nil {
            found.insert(.opensWebAddress)
        }
        return found
    }

    /// Capabilities found in the script that the review request did not name.
    public static func blocked(source: String, named: Set<ScriptCapability>) -> Set<ScriptCapability> {
        detect(source: source).subtracting(named)
    }

    /// Applications the script addresses, in order of first appearance. Used to check Automation permission
    /// before running, so no consent prompt appears in the middle of a turn.
    public static func targetApplications(in source: String) -> [ScriptTarget] {
        targetAnalysis(in: source).targets
    }

    /// The literal targets of both readings of the text, and whether any target is not a literal. A script
    /// with a non-literal target is refused: nothing could be checked or shown for it.
    public static func targetAnalysis(in source: String) -> ScriptTargetAnalysis {
        let stripped = normaliseForTargets(stripComments(source))
        let analysis = TargetScanner.scan(tokens(of: stripped))
        var targets = analysis.targets
        // The raw and continuation-free text as well: a target the comment stripper mistook for a comment
        // or that was split by a continuation mark is still found.
        for reading in [source, stripped] {
            for target in rawLiteralTargets(in: reading) where !targets.contains(target) { targets.append(target) }
        }
        return ScriptTargetAnalysis(targets: targets, hasNonLiteralTarget: analysis.hasNonLiteralTarget)
    }

    private static func rawLiteralTargets(in source: String) -> [ScriptTarget] {
        var found: [ScriptTarget] = []
        let range = NSRange(source.startIndex..., in: source)
        let patterns: [(String, Bool)] = [
            (#"\b(?:application|app)\s+id\s+"([^"]+)""#, true),
            (#"\b(?:application|app)\s+"([^"]+)""#, false),
            (#"\b(?:application\s+)?process\s+"([^"]+)""#, false),
        ]
        var hits: [(Int, ScriptTarget)] = []
        for (pattern, isID) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: source, range: range) {
                guard let nameRange = Range(match.range(at: 1), in: source) else { continue }
                let name = String(source[nameRange])
                hits.append((match.range.location, isID ? .bundleID(name) : .named(name)))
            }
        }
        for (_, target) in hits.sorted(by: { $0.0 < $1.0 }) where !found.contains(target) { found.append(target) }
        return found
    }

    // MARK: Tokens and targets

    enum Token: Equatable {
        case word(String)
        case string(String)
        case pipe(String)
        case other(Character)
    }

    /// Splits comment-free source into words, string literals, pipe-quoted identifiers and punctuation.
    static func tokens(of text: String) -> [Token] {
        var result: [Token] = []
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character.isWhitespace { index += 1; continue }
            if character == "\"" {
                var value = ""
                index += 1
                while index < characters.count, characters[index] != "\"" {
                    if characters[index] == "\\", index + 1 < characters.count { value.append(characters[index + 1]); index += 2; continue }
                    value.append(characters[index]); index += 1
                }
                index += 1
                result.append(.string(value))
            } else if character == "|" {
                var value = ""
                index += 1
                while index < characters.count, characters[index] != "|", characters[index] != "\n" {
                    if characters[index] == "\\", index + 1 < characters.count, characters[index + 1] != "\n" {
                        value.append(characters[index + 1]); index += 2; continue
                    }
                    value.append(characters[index]); index += 1
                }
                if index < characters.count, characters[index] == "|" { index += 1 }
                result.append(.pipe(value))
            } else if character.isLetter || character == "_" {
                var word = ""
                while index < characters.count, characters[index].isLetter || characters[index].isNumber || characters[index] == "_" {
                    word.append(characters[index]); index += 1
                }
                result.append(.word(word.lowercased()))
            } else {
                result.append(.other(character)); index += 1
            }
        }
        return result
    }

    enum TargetScanner {
        /// Words that may follow `application` without naming one (`application support`, `application of`).
        /// Dynamic selectors (`file`, `bundle`, `whose`) are intentionally absent so `tell application file ...`
        /// and `application whose ...` are flagged as non-literal targets.
        private static let notATarget: Set<String> = [
            "to", "of", "is", "as", "and", "or", "then", "else", "end", "with", "without", "class", "support",
            "responses", "in", "the", "if", "not", "contains", "equals",
        ]
        private static let dynamicProcessQualifiers: Set<String> = [
            "first", "second", "third", "last", "every", "some", "frontmost", "back", "middle", "any",
        ]

        static func scan(_ tokens: [Token]) -> ScriptTargetAnalysis {
            var targets: [ScriptTarget] = []
            var nonLiteral = false
            func add(_ target: ScriptTarget) { if !targets.contains(target) { targets.append(target) } }
            func token(_ position: Int) -> Token? { position < tokens.count ? tokens[position] : nil }
            func followedByConcatenation(_ position: Int) -> Bool { token(position) == .other("&") }

            for (position, current) in tokens.enumerated() {
                guard case .word(let word) = current else { continue }
                if word == "application" || word == "app" {
                    if position > 0, tokens[position - 1] == .word("current") { continue }
                    if position > 0, tokens[position - 1] == .word("frontmost") {
                        nonLiteral = true
                        continue
                    }
                    switch token(position + 1) {
                    case .string(let name)?:
                        add(.named(name)); if followedByConcatenation(position + 2) { nonLiteral = true }
                    case .word("id")?:
                        if case .string(let id)? = token(position + 2) {
                            add(.bundleID(id)); if followedByConcatenation(position + 3) { nonLiteral = true }
                        } else { nonLiteral = true }
                    case .word("process")?:
                        if case .string(let name)? = token(position + 2) {
                            add(.named(name)); if followedByConcatenation(position + 3) { nonLiteral = true }
                        } else { nonLiteral = true }
                    case .word(let next)?:
                        if !notATarget.contains(next) { nonLiteral = true }
                    case .pipe?:
                        nonLiteral = true
                    case .other(let symbol)?:
                        if symbol == "(" || symbol == "{" { nonLiteral = true }
                    case nil:
                        break
                    }
                } else if word == "process" || word == "processes" {
                    let prev = position > 0 ? tokens[position - 1] : nil
                    if prev == .word("tell") || prev == .word("of") {
                        if word == "process", case .string(let name)? = token(position + 1) {
                            add(.named(name)); if followedByConcatenation(position + 2) { nonLiteral = true }
                        } else { nonLiteral = true }
                    } else if case .word(let qualifier)? = prev, dynamicProcessQualifiers.contains(qualifier) {
                        nonLiteral = true
                    } else if word == "processes", prev == .word("application") || prev == .word("app") {
                        nonLiteral = true
                    }
                }
            }
            return ScriptTargetAnalysis(targets: targets, hasNonLiteralTarget: nonLiteral)
        }
    }

    // MARK: Text handling

    /// Look-alike letters that fold to the Latin letter they imitate. Not complete (no list can be); it covers
    /// the Cyrillic and Greek letters that are visually identical to Latin ones in a code font.
    private static let lookAlikes: [Character: Character] = [
        "\u{0430}": "a", "\u{0441}": "c", "\u{0435}": "e", "\u{043E}": "o", "\u{0440}": "p", "\u{0445}": "x", "\u{0443}": "y",
        "\u{0456}": "i", "\u{0458}": "j", "\u{0455}": "s", "\u{04BB}": "h", "\u{0501}": "d", "\u{051B}": "q", "\u{051D}": "w",
        "\u{043A}": "k", "\u{043C}": "m", "\u{0442}": "t", "\u{0433}": "r", "\u{0437}": "z",
        "\u{03BF}": "o", "\u{03B1}": "a", "\u{03BD}": "v", "\u{03C1}": "p", "\u{03B9}": "i", "\u{03BA}": "k", "\u{03C5}": "u",
        "\u{03C7}": "x", "\u{03B5}": "e", "\u{03C4}": "t", "\u{03B7}": "n",
        "\u{0131}": "i", "\u{2113}": "l",
    ]

    /// Normalises code outside string literals and pipe-quoted identifiers for target scanning: removes
    /// continuation marks (`¬`) and invisible format characters, compatibility-folds and folds look-alikes,
    /// while leaving string literal contents verbatim so exact app names and bundle IDs are preserved.
    static func normaliseForTargets(_ source: String) -> String {
        var out = ""
        out.reserveCapacity(source.count)
        let scalars = Array(source.unicodeScalars)
        var index = 0
        var inString = false
        var inPipe = false
        while index < scalars.count {
            let current = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            if inString {
                out.unicodeScalars.append(current)
                if current == "\\", let next { out.unicodeScalars.append(next); index += 2; continue }
                if current == "\"" { inString = false }
                index += 1
                continue
            }
            if inPipe {
                out.unicodeScalars.append(current)
                if current == "\\", let next, next != "\n", next != "\r" { out.unicodeScalars.append(next); index += 2; continue }
                if current == "|" || current == "\n" || current == "\r" { inPipe = false }
                index += 1
                continue
            }
            if current == "\"" { inString = true; out.unicodeScalars.append(current); index += 1; continue }
            if current == "|" { inPipe = true; out.unicodeScalars.append(current); index += 1; continue }
            if current == "\u{00AC}" { out.append(" "); index += 1; continue }
            if current.properties.generalCategory == .format { index += 1; continue }
            let compat = String(current).precomposedStringWithCompatibilityMapping
            for ch in compat {
                let lowered = Character(String(ch).lowercased())
                out.append(lookAlikes[lowered] ?? ch)
            }
            index += 1
        }
        return out
    }

    /// Lower-cased, compatibility-folded (full-width, ligatures), continuation marks and invisible characters
    /// removed, look-alikes folded, whitespace collapsed to single spaces.
    static func normalised(_ text: String) -> String {
        var text = text.precomposedStringWithCompatibilityMapping
        // The continuation mark is deleted wherever it is, not only before a line break: `do \u{00AC} -- x` is
        // still `do` followed by what comes next.
        text = text.replacingOccurrences(of: "\u{00AC}", with: " ")
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let folded = String(text.lowercased().map { lookAlikes[$0] ?? $0 })
        return folded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Removes `-- line`, `# line` and nested `(* block *)` comments that sit outside string literals and
    /// pipe-quoted identifiers (`|x--|` is a name, not a comment). A removed comment leaves one space.
    static func stripComments(_ source: String) -> String {
        var out = String.UnicodeScalarView()
        let scalars = Array(source.unicodeScalars)
        var index = 0
        var inString = false
        var inPipe = false
        var blockDepth = 0
        while index < scalars.count {
            let current = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            if blockDepth > 0 {
                if current == "(", next == "*" { blockDepth += 1; index += 2; continue }
                if current == "*", next == ")" {
                    blockDepth -= 1; index += 2
                    if blockDepth == 0 { out.append(" ") }
                    continue
                }
                index += 1
                continue
            }
            if inString {
                out.append(current)
                if current == "\\", let next { out.append(next); index += 2; continue }
                if current == "\"" { inString = false }
                index += 1
                continue
            }
            if inPipe {
                out.append(current)
                // A backslash escapes the next character, so `|a\|"|` is one identifier.
                if current == "\\", let next, next != "\n", next != "\r" { out.append(next); index += 2; continue }
                if current == "|" || current == "\n" || current == "\r" { inPipe = false }
                index += 1
                continue
            }
            if current == "\"" { inString = true; out.append(current); index += 1; continue }
            if current == "|" { inPipe = true; out.append(current); index += 1; continue }
            if current == "(", next == "*" { blockDepth = 1; index += 2; continue }
            if (current == "-" && next == "-") || current == "#" {
                while index < scalars.count, scalars[index] != "\n", scalars[index] != "\r" { index += 1 }
                continue
            }
            out.append(current)
            index += 1
        }
        return String(out)
    }
}
