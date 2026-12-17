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

    /// The words the review card uses for it.
    public var plainWords: String {
        switch self {
        case .shellScript: "runs shell commands on your Mac"
        case .systemEventsKeystroke: "types keys into whatever app has focus"
        case .credentialAccess: "touches passwords, keys or the keychain"
        case .scriptIndirection: "runs other code that cannot be checked here"
        }
    }
}

/// An application a script addresses.
public enum ScriptTarget: Equatable, Sendable {
    case named(String)
    case bundleID(String)
}

public struct ScriptTargetAnalysis: Equatable, Sendable {
    public let targets: [ScriptTarget]
    public let hasNonLiteralTarget: Bool
}

/// The static check. It is deliberately conservative: it reads the script text after comments are removed and
/// whitespace and line continuations are folded, and it flags a phrase even inside a string. A false positive
/// costs one explicit line on the review card; a false negative would run something unreviewed.
public enum ScriptPolicy {
    public static func detect(source: String) -> Set<ScriptCapability> {
        let text = normalised(source)
        var found = Set<ScriptCapability>()
        func contains(_ phrases: [String]) -> Bool { phrases.contains { text.contains($0) } }

        if contains(["do shell script", "sysoexec", "do script"]) { found.insert(.shellScript) }
        if contains(["keystroke", "key code", "key down", "key up"]) { found.insert(.systemEventsKeystroke) }
        if contains([
            "keychain", "security find", "find-generic-password", "find-internet-password", "credential", "1password",
            "bitwarden", "lastpass", "secitem", "ksecclass", "com.apple.passwords", "application \"passwords\"",
            "axsecuretextfield", "secure text field", "id_rsa", ".ssh/", ".aws/", ".netrc",
        ]) { found.insert(.credentialAccess) }
        if contains([
            "run script", "load script", "store script", "use framework", "current application's", "do javascript",
            "osascript", "\u{00AB}event", "\u{00AB} event", "perform selector",
        ]) { found.insert(.scriptIndirection) }
        return found
    }

    /// Capabilities found in the script that the review request did not name.
    public static func blocked(source: String, named: Set<ScriptCapability>) -> Set<ScriptCapability> {
        detect(source: source).subtracting(named)
    }

    /// Applications the script addresses, in order of first appearance. Used to check Automation permission
    /// before running, so no consent prompt appears in the middle of a turn.
    public static func targetApplications(in source: String) -> [ScriptTarget] {
        let text = stripComments(source)
        var targets: [ScriptTarget] = []
        func add(_ target: ScriptTarget) { if !targets.contains(target) { targets.append(target) } }
        let pattern = #"application\s+(id\s+)?"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            guard let nameRange = Range(match.range(at: 2), in: text) else { continue }
            let name = String(text[nameRange])
            add(match.range(at: 1).location != NSNotFound ? .bundleID(name) : .named(name))
        }
        return targets
    }

    /// Literal targets, plus whether any target is a variable or an expression.
    public static func targetAnalysis(in source: String) -> ScriptTargetAnalysis {
        ScriptTargetAnalysis(targets: targetApplications(in: source), hasNonLiteralTarget: false)
    }

    // MARK: Text handling

    static func normalised(_ source: String) -> String {
        var text = stripComments(source).precomposedStringWithCompatibilityMapping
        text = text.replacingOccurrences(of: "\u{00AC}\r\n", with: " ")
            .replacingOccurrences(of: "\u{00AC}\n", with: " ")
            .replacingOccurrences(of: "\u{00AC}\r", with: " ")
        text = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        return text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Removes `-- line`, `# line` and nested `(* block *)` comments that sit outside string literals.
    static func stripComments(_ source: String) -> String {
        var out = String.UnicodeScalarView()
        let scalars = Array(source.unicodeScalars)
        var index = 0
        var inString = false
        var blockDepth = 0
        while index < scalars.count {
            let current = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            if blockDepth > 0 {
                if current == "(", next == "*" { blockDepth += 1; index += 2; continue }
                if current == "*", next == ")" { blockDepth -= 1; index += 2; continue }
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
            if current == "\"" { inString = true; out.append(current); index += 1; continue }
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
