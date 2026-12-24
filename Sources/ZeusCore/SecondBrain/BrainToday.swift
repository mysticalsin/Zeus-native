import Foundation

/// "What do I have today?" straight from the second brain: open Markdown checkboxes, with
/// anything dated today first, then high priority, never the blocked ones. Read-only.
public struct BrainTask: Equatable, Identifiable, Sendable {
    public var title: String
    public var project: String
    public var dueToday: Bool
    public var highPriority: Bool
    public var file: String
    public var id: String { file + "#" + title }

    public init(title: String, project: String, dueToday: Bool, highPriority: Bool, file: String) {
        self.title = title; self.project = project; self.dueToday = dueToday; self.highPriority = highPriority; self.file = file
    }
}

public enum BrainToday {
    /// The connected vault, or a common default location when nothing is connected yet.
    public static func defaultRoot(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        for name in ["Documents/brain", "Documents/Brain", "Documents/Second Brain", "Documents/Obsidian"] {
            let url = home.appendingPathComponent(name, isDirectory: true)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { return url }
        }
        return nil
    }

    /// True when the vault holds more notes than one scan reads.
    public static func isPartial(root: URL, maxFiles: Int = 6000) -> Bool {
        collect(root: root, today: Date(), maxFiles: maxFiles, reading: false).partial
    }

    public static func scan(root: URL, today: Date = Date(), limit: Int = 8, maxFiles: Int = 6000) -> [BrainTask] {
        Array(collect(root: root, today: today, maxFiles: maxFiles, reading: true).tasks.prefix(limit))
    }

    private static func collect(root: URL, today: Date, maxFiles: Int, reading: Bool) -> (tasks: [BrainTask], partial: Bool) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // Notes carry ISO (Gregorian) dates even when the Mac runs another calendar.
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        let stamp = formatter.string(from: today)
        let skip: Set<String> = ["node_modules", "build", "04_Archives", "Archive", "Archives"]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return ([], false) }
        var tasks: [BrainTask] = []
        var files = 0
        var partial = false
        for case let url as URL in walker {
            guard let relative = VaultPathBoundary.relativePath(of: url, in: root) else {
                walker.skipDescendants()
                continue
            }
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                if name.hasPrefix("_") || skip.contains(name) || walker.level > 4 { walker.skipDescendants() }
                continue
            }
            guard url.pathExtension.lowercased() == "md", (values?.fileSize ?? 0) < 512_000 else { continue }
            files += 1
            if files > maxFiles { partial = true; break }
            guard reading else { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let project = projectName(relative)
            for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
                let line = BrainTodayLineBox.trimmedLine(String(raw))
                guard line.hasPrefix("- [ ]") || line.hasPrefix("* [ ]") else { continue }
                let body = String(line.dropFirst(5))
                let lower = body.lowercased()
                if lower.contains("#blocked") || lower.contains("#someday") { continue }
                let dueToday = body.contains(stamp) || lower.contains("#today")
                let high = lower.contains("#priority/high") || lower.contains("⏫") || lower.contains("🔺") || lower.contains("#p1")
                let title = clean(body)
                guard !title.isEmpty else { continue }
                tasks.append(BrainTask(title: title, project: project, dueToday: dueToday, highPriority: high, file: relative))
            }
        }
        let ranked = tasks.enumerated().sorted { a, b in
            let ra = (a.element.dueToday ? 0 : 2) + (a.element.highPriority ? 0 : 1)
            let rb = (b.element.dueToday ? 0 : 2) + (b.element.highPriority ? 0 : 1)
            return ra == rb ? a.offset < b.offset : ra < rb
        }.map(\.element)
        return (ranked, partial)
    }

    private nonisolated(unsafe) static let numberedFolderRegex = try! NSRegularExpression(pattern: #"^\d\d_"#)
    private nonisolated(unsafe) static let ticketPrefixRegex = try! NSRegularExpression(pattern: #"^\s*[A-Z]+-\d+\s+"#)
    private nonisolated(unsafe) static let tagRegex = try! NSRegularExpression(pattern: #"\s#[\w/-]+"#)
    private nonisolated(unsafe) static let emojiDateRegex = try! NSRegularExpression(pattern: #"[📅⏳🛫✅⏫🔺🔼🔽]\s*\d{4}-\d{2}-\d{2}"#)
    private nonisolated(unsafe) static let priorityEmojiRegex = try! NSRegularExpression(pattern: #"[⏫🔺🔼🔽]"#)
    private nonisolated(unsafe) static let wikiLinkRegex = try! NSRegularExpression(pattern: #"\[\[([^\]|]+)\|?([^\]]*)\]\]"#)

    private static func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    static func projectName(_ relative: String) -> String {
        let parts = relative.split(separator: "/").map(String.init)
        if parts.count >= 2 {
            let first = parts[0]
            let range = NSRange(first.startIndex..<first.endIndex, in: first)
            if numberedFolderRegex.firstMatch(in: first, range: range) != nil {
                return parts.count > 2 ? parts[1] : numberedFolderRegex.stringByReplacingMatches(in: first, range: range, withTemplate: "")
            }
            return first
        }
        return (parts.first ?? relative).replacingOccurrences(of: ".md", with: "")
    }

    /// Drops ids, tags, dates and emoji markers so the line reads like a to-do.
    static func clean(_ body: String) -> String {
        var text = body
        text = replacing(ticketPrefixRegex, in: text, with: "")
        text = replacing(tagRegex, in: text, with: "")
        text = replacing(emojiDateRegex, in: text, with: "")
        text = replacing(priorityEmojiRegex, in: text, with: "")
        text = replacing(wikiLinkRegex, in: text, with: "$1")
        return BrainTodayTitleBox.trimmedTitle(text)
    }
}
