import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// A deterministic fix applied after speech recognition ("zeus dot app" → "zeus.app").
public struct Replacement: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var original: String
    public var with: String

    public init(id: UUID = UUID(), original: String, with: String) {
        self.id = id
        self.original = original
        self.with = with
    }
}

/// Words the recognizer should expect (names, jargon) and fixes to apply afterwards.
public struct Vocabulary: Codable, Equatable, Sendable {
    public var words: [String]
    public var replacements: [Replacement]

    public init(words: [String] = [], replacements: [Replacement] = []) {
        self.words = words
        self.replacements = replacements
    }

    /// Hints for the recognizer: trimmed, unique, capped so a long list can't degrade results.
    public var hints: [String] {
        var seen = Set<String>()
        return words
            .map { VocabularyHintBox.trimmedWord($0) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .prefix(100)
            .map { $0 }
    }

    /// Case-insensitive, whole-word replacements, longest phrase first so "new york city"
    /// wins over "new york". Vocabulary words are also restored to their exact casing.
    public func apply(to text: String) -> String {
        var result = text
        let ordered = replacements
            .filter { !$0.original.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.original.count > $1.original.count }
        for rule in ordered {
            result = Self.replaceWholeWord(rule.original, with: rule.with, in: result)
        }
        for word in hints where word.contains(where: \.isUppercase) {
            result = Self.replaceWholeWord(word, with: word, in: result)
        }
        return result
    }

    static func replaceWholeWord(_ target: String, with replacement: String, in text: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: target.trimmingCharacters(in: .whitespaces))
        let pattern = "(?<![\\p{L}\\p{N}])" + escaped + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let template = NSRegularExpression.escapedTemplate(for: replacement)
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// One word per line; "a -> b" lines become replacements. Used by the Settings editor.
    public static func parse(_ text: String) -> Vocabulary {
        var vocabulary = Vocabulary()
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = VocabularyLineBox.trimmedLine(String(raw))
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if let arrow = line.range(of: "->") {
                let from = VocabularyFromBox.trimmedFrom(String(line[..<arrow.lowerBound]))
                let to = line[arrow.upperBound...].trimmingCharacters(in: .whitespaces)
                if !from.isEmpty { vocabulary.replacements.append(Replacement(original: from, with: to)) }
            } else {
                vocabulary.words.append(line)
            }
        }
        return vocabulary
    }

    public var editableText: String {
        (words + replacements.map { "\($0.original) -> \($0.with)" }).joined(separator: "\n")
    }
}

/// What happens to a dictation after it is transcribed.
public struct DictationMode: Codable, Equatable, Identifiable, Sendable {
    public struct Example: Codable, Equatable, Sendable {
        public var input: String
        public var output: String
        public init(input: String, output: String) {
            self.input = input
            self.output = output
        }
    }

    public var key: String
    public var name: String
    public var symbol: String
    /// Empty prompt means plain voice to text: no AI pass, nothing leaves the Mac.
    public var prompt: String
    public var examples: [Example]
    /// Bundle IDs that switch to this mode automatically while frontmost.
    public var activationApps: [String]
    public var useSelectedText: Bool
    public var useClipboard: Bool
    /// Press Return after pasting (chat boxes).
    public var autoSend: Bool

    public var id: String { key }
    public var usesAI: Bool { !DictationModePromptBox.trimmedPrompt(prompt).isEmpty }

    public init(key: String, name: String, symbol: String = "waveform", prompt: String = "", examples: [Example] = [],
                activationApps: [String] = [], useSelectedText: Bool = false, useClipboard: Bool = false, autoSend: Bool = false) {
        self.key = key
        self.name = name
        self.symbol = symbol
        self.prompt = prompt
        self.examples = examples
        self.activationApps = activationApps
        self.useSelectedText = useSelectedText
        self.useClipboard = useClipboard
        self.autoSend = autoSend
    }

    /// ZEUS's own starting set. The prompts are written for ZEUS, short and editable.
    public static let builtIns: [DictationMode] = [
        DictationMode(key: "voice", name: "Voice", symbol: "waveform"),
        DictationMode(
            key: "message", name: "Message", symbol: "bubble.left.fill",
            prompt: "Clean up this spoken message for a chat app. Fix punctuation and obvious speech slips, drop filler words, keep the speaker's tone and language. Keep it short. Return only the message.",
            activationApps: ["com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "com.hnc.Discord", "ru.keepcoder.Telegram"]
        ),
        DictationMode(
            key: "email", name: "Email", symbol: "envelope.fill",
            prompt: "Turn this dictation into a clear email body. Add a greeting and sign-off only if the speaker implied them. Use short paragraphs, keep every fact, keep the speaker's language. Return only the email text.",
            activationApps: ["com.apple.mail", "com.microsoft.Outlook", "com.superhuman.electron"]
        ),
        DictationMode(
            key: "note", name: "Note", symbol: "note.text",
            prompt: "Turn this dictation into a tidy note: a one-line title, then bullet points. Keep every fact and name, remove filler, keep the speaker's language. Return only the note in Markdown.",
            activationApps: ["md.obsidian", "com.apple.Notes", "notion.id"]
        ),
        DictationMode(
            key: "prompt", name: "Agent prompt", symbol: "terminal.fill",
            prompt: "Rewrite this dictation as a precise instruction for a coding agent. Keep file names, commands and identifiers exact, use a short numbered list if there are several steps. Return only the instruction.",
            activationApps: ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "com.todesktop.230313mzl4w4u92", "dev.warp.Warp-Stable"],
            useSelectedText: true
        ),
    ]

    /// The mode for the app in front: a mode that lists the app wins, otherwise the chosen one.
    public static func resolve(_ modes: [DictationMode], selectedKey: String, frontmostBundleID: String?, autoSwitch: Bool) -> DictationMode {
        if autoSwitch, let bundle = frontmostBundleID,
           let match = modes.first(where: { $0.activationApps.contains(bundle) }) {
            return match
        }
        return modes.first { $0.key == selectedKey } ?? modes.first ?? builtIns[0]
    }

    /// The text sent to the language model for an AI mode.
    public func buildPrompt(transcript: String, selectedText: String?, clipboard: String?, appName: String?) -> String {
        var parts = ["# Instructions", prompt]
        if !examples.isEmpty {
            parts.append("# Examples")
            for example in examples {
                parts.append("Input: \(example.input)\nOutput: \(example.output)")
            }
        }
        if let appName, !appName.isEmpty { parts.append("# Active app\n\(appName)") }
        if useSelectedText, let selectedText, !selectedText.isEmpty { parts.append("# Selected text\n\(selectedText)") }
        if useClipboard, let clipboard, !clipboard.isEmpty { parts.append("# Clipboard\n\(clipboard)") }
        parts.append("# Dictation\n\(transcript)")
        return parts.joined(separator: "\n\n")
    }
}

/// One finished dictation, kept on this Mac only. Field names follow the common
/// `meta.json` shape used by dictation tools so existing scripts can read the folder.
public struct DictationRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var datetime: Date
    /// Milliseconds of audio.
    public var duration: Int
    /// Milliseconds from release to text.
    public var processingTime: Int
    public var modeKey: String
    public var modeName: String
    public var rawResult: String
    public var result: String
    public var appBundleID: String?
    public var appName: String?
    public var inserted: Bool
    public var source: String
    /// Which speech engine heard it (`TranscriptionEngineKind` raw value); nil in older records.
    public var engine: String?

    public init(id: String = UUID().uuidString, datetime: Date = Date(), duration: Int, processingTime: Int,
                modeKey: String, modeName: String, rawResult: String, result: String,
                appBundleID: String? = nil, appName: String? = nil, inserted: Bool = false, source: String = "microphone",
                engine: String? = nil) {
        self.id = id
        self.datetime = datetime
        self.duration = duration
        self.processingTime = processingTime
        self.modeKey = modeKey
        self.modeName = modeName
        self.rawResult = rawResult
        self.result = result
        self.appBundleID = appBundleID
        self.appName = appName
        self.inserted = inserted
        self.source = source
        self.engine = engine
    }

    public var wordCount: Int { result.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count }
}

/// What a history read found: the readable records and the metadata files that were not.
public struct DictationHistoryLoad: Sendable {
    public var records: [DictationRecord]
    /// Backup (or, if the move failed, original) locations of unreadable `meta.json` files.
    public var problems: [URL]

    public var isClean: Bool { problems.isEmpty }
}

/// The id, mode key, or folder name is not one plain name inside the dictate folder.
public enum DictationAssetRefusal: Error, Equatable, Sendable {
    case identity
}

/// Names and bytes for one dictate folder. A parent segment, a URL, or a symlink is not a save path.
/// Writes use `O_NOFOLLOW` and `rename`, so a symlink or a hard link is not the file that gets replaced.
enum DictationAssetPath {
    enum NodeKind {
        case absent, directory, file, symlink, unusable
    }

    static func admits(_ name: String) -> Bool {
        guard (1...64).contains(name.count), !name.hasPrefix("."), !name.contains("..") else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...90, 97...122, 45, 95: true
            default: false
            }
        }
    }

    static func lexical(_ name: String, under parent: URL) -> URL? {
        guard admits(name) else { return nil }
        let child = parent.appendingPathComponent(name, isDirectory: true)
        guard child.lastPathComponent == name else { return nil }
        let base = parent.standardizedFileURL.path
        let path = child.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        guard path.hasPrefix(prefix) else { return nil }
        return child
    }

    static func nodeKind(_ path: String) -> NodeKind {
        var info = stat()
        guard lstat(path, &info) == 0 else { return errno == ENOENT ? .absent : .unusable }
        let kind = mode_t(info.st_mode) & mode_t(S_IFMT)
        if kind == mode_t(S_IFLNK) { return .symlink }
        if kind == mode_t(S_IFDIR) { return .directory }
        if kind == mode_t(S_IFREG) { return .file }
        return .unusable
    }

    static func commit(_ data: Data, named name: String, in directory: URL) throws {
        guard admitsFileName(name) else { throw DictationAssetRefusal.identity }
        let destination = directory.appendingPathComponent(name)
        guard destination.lastPathComponent == name else { throw DictationAssetRefusal.identity }
        switch nodeKind(destination.path) {
        case .absent, .file: break
        default: throw DictationAssetRefusal.identity
        }
        let temporaryName = ".\(name).\(UUID().uuidString).tmp"
        let temporary = directory.appendingPathComponent(temporaryName)
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw DictationAssetRefusal.identity }
        var opened = true
        do {
            if !data.isEmpty {
                try data.withUnsafeBytes { buffer in
                    guard let base = buffer.baseAddress else { throw DictationAssetRefusal.identity }
                    var offset = 0
                    while offset < buffer.count {
                        let amount = write(fd, base.advanced(by: offset), buffer.count - offset)
                        if amount < 0, errno == EINTR { continue }
                        guard amount > 0 else { throw DictationAssetRefusal.identity }
                        offset += amount
                    }
                }
            }
            let closed = close(fd)
            opened = false
            guard closed == 0 else { throw DictationAssetRefusal.identity }
            switch nodeKind(destination.path) {
            case .absent, .file: break
            default: throw DictationAssetRefusal.identity
            }
            guard rename(temporary.path, destination.path) == 0 else { throw DictationAssetRefusal.identity }
        } catch {
            if opened { _ = close(fd) }
            if nodeKind(temporary.path) != .absent { _ = unlink(temporary.path) }
            throw error
        }
    }

    static func readRegular(at url: URL) -> Data? {
        guard nodeKind(url.path) == .file else { return nil }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { _ = close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { return nil }
        let kind = mode_t(info.st_mode) & mode_t(S_IFMT)
        guard kind == mode_t(S_IFREG), info.st_size >= 0, info.st_size <= 512 * 1024 * 1024 else { return nil }
        let count = Int(info.st_size)
        if count == 0 { return Data() }
        var data = Data(count: count)
        var filled = 0
        let complete = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            while filled < count {
                let amount = read(fd, base.advanced(by: filled), count - filled)
                if amount < 0, errno == EINTR { continue }
                guard amount > 0 else { return false }
                filled += amount
            }
            return true
        }
        guard complete, filled == count else { return nil }
        return data
    }

    private static func admitsFileName(_ name: String) -> Bool {
        guard (1...80).contains(name.count), !name.hasPrefix("."), !name.contains("..") else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...90, 97...122, 45, 46, 95: true
            default: false
            }
        }
    }
}

/// Dictation history, modes and vocabulary as plain JSON under one folder:
/// `history/<id>/meta.json`, `modes/<key>.json`, `vocabulary.json`.
/// A recording's audio is `history/<id>/audio.wav`. The id and the mode key are only that folder name.
public struct DictationStore: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    private var historyDir: URL { root.appendingPathComponent("history", isDirectory: true) }
    private var modesDir: URL { root.appendingPathComponent("modes", isDirectory: true) }
    private var vocabularyURL: URL { root.appendingPathComponent("vocabulary.json") }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func save(_ record: DictationRecord) throws {
        let folder = try makeAssetFolder(id: record.id)
        try DictationAssetPath.commit(Self.encoder().encode(record), named: "meta.json", in: folder)
    }

    /// Writes the dictate recording next to its history folder. A refused id writes nothing.
    public func retainAudio(_ data: Data, id: String) throws {
        let folder = try makeAssetFolder(id: id)
        try DictationAssetPath.commit(data, named: "audio.wav", in: folder)
    }

    /// Bytes of `audio.wav` when that id is still a regular file inside its history folder.
    public func readAudio(id: String) -> Data? {
        guard let folder = assetFolderIfPresent(id: id) else { return nil }
        return DictationAssetPath.readRegular(at: folder.appendingPathComponent("audio.wav"))
    }

    /// True when `audio.wav` is a regular file in that history folder. A symlink is not audio.
    public func hasRetainedAudio(id: String) -> Bool {
        guard let folder = assetFolderIfPresent(id: id) else { return false }
        return DictationAssetPath.nodeKind(folder.appendingPathComponent("audio.wav").path) == .file
    }

    /// Newest first. A corrupt metadata file is set aside (see `loadHistory`).
    public func history(limit: Int = 200) -> [DictationRecord] {
        loadHistory(limit: limit).records
    }

    /// Newest first, plus any metadata file that could not be read. An unreadable `meta.json`, and one
    /// whose id is not the folder name, is moved aside to `meta.json.<timestamp>.corrupt` (0600) so it
    /// is never overwritten, and listed in `problems`. A symlink folder or file is not an asset.
    /// Folders with no `meta.json` are not an error.
    public func loadHistory(limit: Int = 200, now: Date = Date()) -> DictationHistoryLoad {
        guard DictationAssetPath.nodeKind(historyDir.path) == .directory else {
            return DictationHistoryLoad(records: [], problems: [])
        }
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: historyDir, includingPropertiesForKeys: nil)) ?? []
        var records: [DictationRecord] = []
        var problems: [URL] = []
        for folder in folders {
            let name = folder.lastPathComponent
            guard assetFolderIfPresent(id: name) != nil else { continue }
            let meta = historyDir.appendingPathComponent(name, isDirectory: true).appendingPathComponent("meta.json")
            switch DictationAssetPath.nodeKind(meta.path) {
            case .file:
                if let data = DictationAssetPath.readRegular(at: meta),
                   let record = try? Self.decoder().decode(DictationRecord.self, from: data), record.id == name {
                    records.append(record)
                } else {
                    problems.append(Self.quarantine(meta, now: now))
                }
            case .absent, .symlink, .directory, .unusable:
                continue
            }
        }
        return DictationHistoryLoad(records: Array(records.sorted { $0.datetime > $1.datetime }.prefix(limit)), problems: problems)
    }

    /// Moves a bad file next to itself as a `.corrupt` backup. Returns the backup, or the original
    /// location when the move failed (the file is then left untouched).
    private static func quarantine(_ file: URL, now: Date) -> URL {
        let fm = FileManager.default
        let stamp = Int(now.timeIntervalSince1970)
        var backup = file.deletingLastPathComponent().appendingPathComponent("\(file.lastPathComponent).\(stamp).corrupt")
        var counter = 1
        while fm.fileExists(atPath: backup.path) {
            backup = file.deletingLastPathComponent().appendingPathComponent("\(file.lastPathComponent).\(stamp)-\(counter).corrupt")
            counter += 1
        }
        do {
            try fm.moveItem(at: file, to: backup)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            return backup
        } catch {
            return file
        }
    }

    public func delete(_ id: String) {
        guard let folder = assetFolderIfPresent(id: id) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// `history/<id>` when that id is one real directory name. A symlink is not a folder.
    private func makeAssetFolder(id: String) throws -> URL {
        let history = try requireDirectory("history", under: root, createParents: true)
        return try requireDirectory(id, under: history, createParents: false)
    }

    private func assetFolderIfPresent(id: String) -> URL? {
        guard let history = DictationAssetPath.lexical("history", under: root),
              DictationAssetPath.nodeKind(history.path) == .directory,
              let folder = DictationAssetPath.lexical(id, under: history),
              DictationAssetPath.nodeKind(folder.path) == .directory else { return nil }
        return folder
    }

    private func requireDirectory(_ name: String, under parent: URL, createParents: Bool) throws -> URL {
        guard let child = DictationAssetPath.lexical(name, under: parent) else { throw DictationAssetRefusal.identity }
        switch DictationAssetPath.nodeKind(child.path) {
        case .directory:
            return child
        case .absent:
            try FileManager.default.createDirectory(at: child, withIntermediateDirectories: createParents)
            guard DictationAssetPath.nodeKind(child.path) == .directory else { throw DictationAssetRefusal.identity }
            return child
        case .file, .symlink, .unusable:
            throw DictationAssetRefusal.identity
        }
    }

    /// Removes records older than `days` (0 keeps everything). Returns how many went. Nothing is
    /// removed when the history had an unreadable file: a failed load never drives deletion.
    @discardableResult
    public func prune(olderThanDays days: Int, now: Date = Date()) -> Int {
        guard days > 0 else { return 0 }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let load = loadHistory(limit: .max, now: now)
        guard load.isClean else { return 0 }
        let old = load.records.filter { $0.datetime < cutoff }
        old.forEach { delete($0.id) }
        return old.count
    }

    /// Built-ins, overridden or extended by any JSON files in `modes/`.
    public func modes() -> [DictationMode] {
        var modes = DictationMode.builtIns
        guard DictationAssetPath.nodeKind(modesDir.path) == .directory else { return modes }
        let files = (try? FileManager.default.contentsOfDirectory(at: modesDir, includingPropertiesForKeys: nil)) ?? []
        for file in files.filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let key = String(file.lastPathComponent.dropLast(".json".count))
            guard DictationAssetPath.admits(key), DictationAssetPath.nodeKind(file.path) == .file else { continue }
            guard let data = DictationAssetPath.readRegular(at: file),
                  let mode = try? Self.decoder().decode(DictationMode.self, from: data), mode.key == key else { continue }
            if let index = modes.firstIndex(where: { $0.key == mode.key }) { modes[index] = mode } else { modes.append(mode) }
        }
        return modes
    }

    public func save(_ mode: DictationMode) throws {
        let folder = try requireDirectory("modes", under: root, createParents: true)
        guard DictationAssetPath.admits(mode.key) else { throw DictationAssetRefusal.identity }
        try DictationAssetPath.commit(Self.encoder().encode(mode), named: "\(mode.key).json", in: folder)
    }

    /// Removes one mode file inside `modes/`. A parent key or a symlink is left where it is.
    public func deleteMode(key: String) {
        guard DictationAssetPath.admits(key), DictationAssetPath.nodeKind(modesDir.path) == .directory else { return }
        let file = modesDir.appendingPathComponent("\(key).json")
        guard file.lastPathComponent == "\(key).json", DictationAssetPath.nodeKind(file.path) == .file else { return }
        try? FileManager.default.removeItem(at: file)
    }

    public func vocabulary() -> Vocabulary {
        guard DictationAssetPath.nodeKind(root.path) == .directory,
              let data = DictationAssetPath.readRegular(at: vocabularyURL) else { return Vocabulary() }
        return (try? Self.decoder().decode(Vocabulary.self, from: data)) ?? Vocabulary()
    }

    public func save(_ vocabulary: Vocabulary) throws {
        switch DictationAssetPath.nodeKind(root.path) {
        case .directory:
            break
        case .absent:
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            guard DictationAssetPath.nodeKind(root.path) == .directory else { throw DictationAssetRefusal.identity }
        case .file, .symlink, .unusable:
            throw DictationAssetRefusal.identity
        }
        try DictationAssetPath.commit(Self.encoder().encode(vocabulary), named: "vocabulary.json", in: root)
    }
}

/// The blank check for a word inside `Vocabulary.hints`.
/// This type does not read a file, a network, or a clock.
public enum VocabularyHintBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespaces` and `CharacterSet.whitespacesAndNewlines` treat U+200B as blank, so a word is not asked of those sets.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedWord(_ word: String) -> String {
        let scalars = word.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}

/// The blank trim for a line inside `Vocabulary.parse`.
/// This type does not read a file, a network, or a clock.
public enum VocabularyLineBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespaces` treats U+200B as blank, so a vocabulary line is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLine(_ line: String) -> String {
        let scalars = line.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}

/// The blank trim for the original side of an arrow inside `Vocabulary.parse`.
/// This type does not read a file, a network, or a clock.
public enum VocabularyFromBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespaces` treats U+200B as blank, so a replacement original is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedFrom(_ from: String) -> String {
        let scalars = from.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}

/// The blank trim for the prompt inside `DictationMode.usesAI`.
/// This type does not read a file, a network, or a clock.
public enum DictationModePromptBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a mode prompt is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedPrompt(_ prompt: String) -> String {
        let scalars = prompt.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}
