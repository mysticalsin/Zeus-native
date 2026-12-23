import Foundation

// The fixed-message idea is adapted from Hover (MIT, Copyright (c) 2026 Prompt Advisers),
// src-rust/src/providers.rs `cli_failure` at commit 10cbaa6. See NOTICES.md.

/// Why a CLI run failed, as one of a few fixed sentences. A CLI's own text can repeat a private prompt or the screen,
/// so it is only matched here and never shown. The wording keeps the words the router and the spoken errors look for.
public enum CLIFailure: CaseIterable, Sendable {
    case notSignedIn, rateLimited, offline, timedOut, unsupportedFlag, tooMuchOutput, failed

    public static func classify(stderr: String, result: String? = nil) -> CLIFailure {
        // Some CLIs log the request on stderr: read their error lines, or the last line when there are none.
        let lines = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        var said = lines.filter { $0.hasPrefix("error") || $0.prefix(60).contains(" error ") }
        if said.isEmpty, let last = lines.last { said = [last] }
        let text = (said + [result?.lowercased() ?? ""]).joined(separator: "\n")
        func has(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        // A status code counts only as a whole word: request ids and paths are full of digit runs.
        func code(_ number: String) -> Bool { text.range(of: "\\b\(number)\\b", options: .regularExpression) != nil }
        if has(["unexpected argument", "unknown option", "unknown argument", "unknown feature", "unrecognized"]) { return .unsupportedFlag }
        if has(["usage limit", "rate limit", "hit your limit", "hit your weekly", "weekly limit", "session limit", "spend limit",
                "limit reached", "quota", "credit balance"]) || code("429") { return .rateLimited }
        if has(["not logged in", "not signed in", "please log in", "/login", "login required", "unauthorized",
                "sign in again", "authentication", "api key"]) || code("401") { return .notSignedIn }
        if has(["could not connect", "connection error", "network error", "enotfound", "econnrefused", "offline",
                "error sending request", "stream disconnected", "could not resolve"]) { return .offline }
        if has(["timed out", "timeout", "in time"]) { return .timedOut }
        return .failed
    }

    public func message(_ title: String, incomplete: Bool = false) -> String {
        let text = switch self {
        case .notSignedIn: "\(title) is not signed in. Check its login in Settings."
        case .rateLimited: "\(title) reached its usage limit. Try again later."
        case .offline: "\(title) couldn't be reached. Check your network connection."
        case .timedOut: "\(title) gave no answer in time."
        case .unsupportedFlag: "\(title) is missing a setting Zeus needs. Update it, then try again."
        case .tooMuchOutput: "\(title) sent far too much text, so Zeus stopped it."
        case .failed: "\(title) stopped with an error."
        }
        return incomplete ? "\(text) The answer is incomplete." : text
    }

    /// The help probe gave nothing (a slow Mac, a broken install): not the same as a CLI that keeps its tools.
    public static func couldNotCheck(_ title: String) -> String {
        "Zeus couldn't check whether \(title) can run with its tools off, so it didn't show it the screen. Try again."
    }

    /// What an engine that cannot run without tools says instead of reading the screen.
    public static func keepsTools(_ title: String) -> String {
        "\(title) can't run with its tools off, so Zeus didn't show it the screen."
    }
}
