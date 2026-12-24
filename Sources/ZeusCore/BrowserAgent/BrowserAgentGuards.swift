import Foundation

/// The tab a run works in. It moves only where the agent itself goes: a tab it opened, a switch it
/// was allowed to make, or a new tab its own click produced. A tab the person picks is not followed.
public struct BrowserAgentTabPin: Sendable, Equatable {
    public static let switchedCode = "user_switched"
    public private(set) var pinned: Int?
    private var owned: Set<Int> = []
    private var beforeClick: Set<Int>?

    public init() {}

    public func owns(_ tab: Int) -> Bool { owned.contains(tab) }

    /// Note the open tabs just before a click, so a tab it opens can be told apart from an old one.
    public mutating func willClick(openTabs: Set<Int>) { beforeClick = openTabs }

    public mutating func agentMoved(to tab: Int) {
        pinned = tab
        owned.insert(tab)
        beforeClick = nil
    }

    /// Whether the tab now in front is the run's. `opener` is the tab that opened it, if Chrome says.
    public mutating func accepts(active: Int?, opener: Int?) -> Bool {
        defer { beforeClick = nil }
        guard let pinned else {
            if let active { agentMoved(to: active) }
            return true
        }
        guard let active else { return false }
        if active == pinned { return true }
        guard let beforeClick, !beforeClick.contains(active), opener == pinned else { return false }
        agentMoved(to: active)
        return true
    }
}

/// What a run has been trusted with. It travels with a paused run, so "continue" grants nothing new.
public struct BrowserAgentGuardState: Sendable, Equatable {
    /// The person's own words, when the goal was written by a model. nil means the goal is the person's.
    public var personWords: String?
    public var startHost: String?
    public var approvedHosts: Set<String> = []
    /// Set once the run reads a tab it does not own.
    public var readAnotherTab = false

    public init() {}
}

/// Which sites a run may open without asking.
public enum BrowserAgentHosts {
    private static let commonSuffixes: Set<String> = ["com", "fr", "ca", "co.uk", "de", "org", "net"]

    public static func host(_ url: String) -> String {
        var host = (URL(string: url)?.host ?? "").lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return host
    }

    /// `host` is one of `domains` or a subdomain of one.
    public static func within(_ host: String, _ domains: Set<String>) -> Bool {
        domains.contains { domain in
            let wanted = domain.lowercased()
            return !wanted.isEmpty && (host == wanted || host.hasSuffix("." + wanted))
        }
    }

    /// The goal names the site: its domain ("zalando.fr"), or its name as a word ("Amazon") when the
    /// address is that name under a common ending. A look-alike such as amazon.attacker.net is not it.
    public static func named(_ host: String, in goal: String) -> Bool {
        guard !host.isEmpty else { return false }
        let domainMarks = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        let tokens = goal.lowercased().components(separatedBy: domainMarks.inverted)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".-")) }
            .filter { $0.contains(".") }
        // A written address is that host, with or without "www": other subdomains must be written out.
        if tokens.contains(where: { $0 == host || "www." + $0 == host || $0 == "www." + host }) { return true }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return false }
        let compound = labels.count >= 3 && ["co", "com"].contains(labels[labels.count - 2]) && labels[labels.count - 1].count == 2
        let suffix = labels.suffix(compound ? 2 : 1).joined(separator: ".")
        guard commonSuffixes.contains(suffix) else { return false }
        let main = compound ? 3 : 2
        guard labels.count == main || (labels.count == main + 1 && labels[0] == "www") else { return false }
        let name = labels[labels.count - main]
        let words = BrowserAgentSafety.normalized(goal)
        return name.count > 2 && BrowserAgentSafety.has(words, BrowserAgentSafety.normalized(name).trimmingCharacters(in: .whitespaces))
    }

    /// A public name on the internet: no local machine, private address or bare host name.
    public static func isPublic(_ host: String) -> Bool {
        !host.isEmpty && BrowserPageWatch.validatedURL("https://\(host)/") != nil
    }
}
