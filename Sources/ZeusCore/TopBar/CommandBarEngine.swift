import Foundation

/// Pure unified search engine backing Zeus's single command field across apps, front-app menus,
/// files, clipboard history, snippets, listening ports, settings, and quick actions.
public enum CommandBarEngine {
    public enum Category: String, Equatable, Sendable, CaseIterable {
        case calculator
        case action
        case window
        case application
        case menuItem
        case clipboard
        case snippet
        case emoji
        case script
        case port
        case setting
        case file

        public var label: String {
            switch self {
            case .calculator: "Calc"
            case .action: "Action"
            case .window: "Window"
            case .application: "App"
            case .menuItem: "Menu"
            case .clipboard: "Clipboard"
            case .snippet: "Snippet"
            case .emoji: "Emoji"
            case .script: "Script"
            case .port: "Port"
            case .setting: "Setting"
            case .file: "File"
            }
        }
    }

    public struct SavedScript: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var command: String
        public var requiresConfirmation: Bool

        public init(id: UUID = UUID(), name: String, command: String, requiresConfirmation: Bool = true) {
            self.id = id
            self.name = name
            self.command = command
            self.requiresConfirmation = requiresConfirmation
        }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public var id: String
        public var category: Category
        public var title: String
        public var subtitle: String
        public var keywords: String
        public var symbol: String
        public var payload: String

        public init(
            id: String,
            category: Category,
            title: String,
            subtitle: String = "",
            keywords: String = "",
            symbol: String = "magnifyingglass",
            payload: String = ""
        ) {
            self.id = id
            self.category = category
            self.title = title
            self.subtitle = subtitle
            self.keywords = keywords
            self.symbol = symbol
            self.payload = payload
        }
    }

    /// Ranks items against one search field query. A leading `:` narrows directly to active ports (e.g. `:3000`).
    public static func search(_ rawQuery: String, in items: [Item], limit: Int = 24) -> [Item] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return Array(items.prefix(max(1, limit)))
        }
        let portQuery: String? = query.hasPrefix(":") && query.dropFirst().allSatisfy({ $0.isNumber || $0.isWhitespace })
            ? String(query.dropFirst())
            : nil
        let tokens = (portQuery ?? query)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else {
            if portQuery != nil {
                return Array(items.filter { $0.category == .port }.prefix(max(1, limit)))
            }
            return Array(items.prefix(max(1, limit)))
        }

        var scored: [(score: Int, index: Int, item: Item)] = []
        for (index, item) in items.enumerated() {
            if portQuery != nil, item.category != .port { continue }
            guard let score = matchScore(item: item, tokens: tokens, fullQuery: (portQuery ?? query).lowercased()) else {
                continue
            }
            scored.append((score, index, item))
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.item.title.count != rhs.item.title.count { return lhs.item.title.count < rhs.item.title.count }
            return lhs.index < rhs.index
        }
        return Array(scored.prefix(max(1, limit)).map(\.item))
    }

    /// Moves selection up or down with wrap-around across the visible hit count.
    public static func stepSelection(current: Int, delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let mod = (current + delta) % count
        return mod >= 0 ? mod : mod + count
    }

    private static func matchScore(item: Item, tokens: [String], fullQuery: String) -> Int? {
        if item.category == .calculator { return 1000 }
        let title = item.title.lowercased()
        let subtitle = item.subtitle.lowercased()
        let haystack = "\(title) \(subtitle) \(item.keywords.lowercased()) \(item.category.label.lowercased())"
        for token in tokens where !haystack.contains(token) {
            return nil
        }
        var score = 0
        if title == fullQuery { score += 200 }
        else if title.hasPrefix(fullQuery) { score += 120 }
        else if title.contains(fullQuery) { score += 70 }
        for token in tokens {
            if title.hasPrefix(token) { score += 40 }
            else if title.contains(" \(token)") { score += 30 }
            else if title.contains(token) { score += 20 }
            else if subtitle.contains(token) { score += 10 }
            else { score += 5 }
        }
        switch item.category {
        case .calculator: score += 100
        case .action: score += 12
        case .window: score += 11
        case .application: score += 10
        case .script: score += 9
        case .port: score += 8
        case .emoji: score += 7
        case .menuItem: score += 6
        case .snippet: score += 5
        case .clipboard: score += 4
        case .setting: score += 3
        case .file: score += 2
        }
        return score
    }
}
