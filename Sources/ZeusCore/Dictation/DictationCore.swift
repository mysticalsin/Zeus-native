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
        DictationMode(
            key: "edit", name: "Edit selection", symbol: "wand.and.stars",
            prompt: "Apply the speaker's spoken edit instruction to the selected text. Keep the original tone, formatting, and language unless asked to change them. If no text was selected, clean up the spoken text instead. Return only the final text with no commentary.",
            useSelectedText: true
        ),
        DictationMode(
            key: "code", name: "Code", symbol: "chevron.left.forwardslash.chevron.right",
            prompt: "Clean up this technical dictation for an IDE or code comment. Preserve exact symbol names, camelCase, snake_case, paths, CLI flags, and types. Fix punctuation and drop filler words. Return only the cleaned text.",
            activationApps: ["com.apple.dt.Xcode", "com.microsoft.VSCode", "dev.zed.Zed", "com.exafunction.windsurf"],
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
    public func buildPrompt(transcript: String, selectedText: String?, clipboard: String?, appName: String?,
                            windowTitle: String? = nil, browserURL: String? = nil) -> String {
        var parts = ["# Instructions", prompt]
        if !examples.isEmpty {
            parts.append("# Examples")
            for example in examples {
                parts.append("Input: \(example.input)\nOutput: \(example.output)")
            }
        }
        if let appName, !appName.isEmpty { parts.append("# Active app\n\(appName)") }
        if let windowTitle, !windowTitle.isEmpty { parts.append("# Active window\n\(windowTitle)") }
        if let browserURL, !browserURL.isEmpty { parts.append("# Active page\n\(browserURL)") }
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

/// The folder name of one dictate recording or mode key. A path, a URL, or a parent reference is not an id.
public enum DictationAssetID {
    /// One history folder or mode key: letters, digits, and `-._`, without a leading dot or a parent segment.
    public static func admits(_ id: String) -> Bool {
        guard (1...64).contains(id.count), !id.hasPrefix("."), !id.contains(".."), !id.utf8.contains(0) else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...90, 97...122: true
            case 45, 46, 95: true
            default: false
            }
        }
    }
}

/// Samples still held after a cancel. Only the session that owns the buffer drops them.
public enum DictateCaptureRelease {
    public static func keptSamples(owner: Int, current: Int, samples: [Float]) -> [Float] {
        owner == current ? [] : samples
    }
}

/// Dictation history, modes and vocabulary as plain JSON under one folder:
/// `history/<id>/meta.json`, `modes/<key>.json`, `vocabulary.json`.
/// A dictate recording is `history/<id>/audio.wav`. The id and mode key are only that single name.
/// Directory and file descriptors are opened with `O_NOFOLLOW`, so a symlink cannot move or redirect assets.
public struct DictationStore: Sendable {
    public let root: URL

    public init(root: URL) { self.root = root }

    private var historyDir: URL { root.appendingPathComponent("history", isDirectory: true) }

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
        try writeInsideHistory(id: record.id, name: "meta.json", data: try Self.encoder().encode(record))
    }

    /// Writes `history/<id>/audio.wav`. A refused id, or a symlink in that path, writes nothing.
    public func retainAudio(_ data: Data, id: String) throws {
        try writeInsideHistory(id: id, name: "audio.wav", data: data)
    }

    /// Bytes of `audio.wav` when the id is still a regular file inside its history folder.
    /// A symlink is not read.
    public func readAudio(id: String) -> Data? {
        guard let data = try? withAsset(id: id, create: false, { DictateHistoryIO.readRegular($0, name: "audio.wav") }) else {
            return nil
        }
        return data
    }

    /// True when `audio.wav` is a regular file in that history folder. A symlink is not audio.
    public func hasRetainedAudio(id: String) -> Bool {
        (try? withAsset(id: id, create: false, { DictateHistoryIO.isRegularFile($0, name: "audio.wav") })) ?? false
    }

    func containsAudio(id: String) -> Bool {
        hasRetainedAudio(id: id)
    }

    /// Reads one history entry directly by `id` (O_NOFOLLOW) without scanning every folder under `history/`.
    public func load(id: String) -> DictationRecord? {
        guard DictationAssetID.admits(id) else { return nil }
        guard let meta = try? withAsset(id: id, create: false, { DictateHistoryIO.meta($0) }),
              case .bytes(let data) = meta,
              let record = try? Self.decoder().decode(DictationRecord.self, from: data),
              record.id == id else { return nil }
        return record
    }

    /// Newest first. A corrupt metadata file is set aside (see `loadHistory`).
    public func history(limit: Int = 200) -> [DictationRecord] {
        loadHistory(limit: limit).records
    }

    /// Newest first, plus any metadata file that could not be read. An unreadable `meta.json`, and one
    /// whose id is not the folder name, is moved aside to `meta.json.<timestamp>.corrupt` (0600) so it
    /// is never overwritten, and listed in `problems`. A symlink is not an asset and is not followed.
    /// Folders with no `meta.json` are not an error.
    public func loadHistory(limit: Int = 200, now: Date = Date()) -> DictationHistoryLoad {
        guard let store = try? DictateHistoryIO.openStore(root, create: false) else {
            return DictationHistoryLoad(records: [], problems: [])
        }
        defer { _ = close(store) }
        guard let history = try? DictateHistoryIO.openHistory(store, create: false) else {
            return DictationHistoryLoad(records: [], problems: [])
        }
        defer { _ = close(history) }
        guard let names = DictateHistoryIO.childNames(history) else {
            return DictationHistoryLoad(records: [], problems: [])
        }
        var records: [DictationRecord] = []
        var problems: [URL] = []
        let decoder = Self.decoder()
        for name in names {
            guard DictationAssetID.admits(name), DictateHistoryIO.isRealDirectory(history, name: name) else { continue }
            let folder = openat(history, name, DictateHistoryIO.directoryFlags)
            guard folder >= 0 else { continue }
            defer { _ = close(folder) }
            switch DictateHistoryIO.meta(folder) {
            case .absent, .link:
                continue
            case .bytes(let data):
                if let record = try? decoder.decode(DictationRecord.self, from: data), record.id == name {
                    records.append(record)
                } else {
                    problems.append(setAside(folder, id: name, now: now))
                }
            case .unreadable:
                problems.append(setAside(folder, id: name, now: now))
            }
        }
        let ordered = records.sorted { $0.datetime > $1.datetime }
        return DictationHistoryLoad(records: Array(ordered.prefix(limit)), problems: problems)
    }

    public func delete(_ id: String) {
        guard DictationAssetID.admits(id) else { return }
        guard let store = try? DictateHistoryIO.openStore(root, create: false) else { return }
        defer { _ = close(store) }
        // A symlinked history folder is not opened, so deletion cannot land in its target.
        guard let history = try? DictateHistoryIO.openHistory(store, create: false) else { return }
        defer { _ = close(history) }
        do {
            let folder = try DictateHistoryIO.openAsset(history, id: id, create: false)
            DictateHistoryIO.removeContents(folder)
            _ = close(folder)
            _ = unlinkat(history, id, AT_REMOVEDIR)
        } catch DictateHistoryIO.Failure.refused {
            var info = stat()
            if fstatat(history, id, &info, AT_SYMLINK_NOFOLLOW) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFLNK) {
                _ = unlinkat(history, id, 0)
            }
        } catch {
            return
        }
    }

    private func writeInsideHistory(id: String, name: String, data: Data) throws {
        try withAsset(id: id, create: true) { folder in
            try DictateHistoryIO.writeReplacing(folder, name: name, data: data)
        }
    }

    private func withAsset<T>(id: String, create: Bool, _ body: (Int32) throws -> T) throws -> T {
        guard DictationAssetID.admits(id) else { throw DictationAssetRefusal.identity }
        let store = try Self.publicFile(DictateHistoryIO.openStore(root, create: create))
        var history: Int32 = -1
        var asset: Int32 = -1
        defer {
            if asset >= 0 { _ = close(asset) }
            if history >= 0 { _ = close(history) }
            _ = close(store)
        }
        history = try Self.publicFile(DictateHistoryIO.openHistory(store, create: create))
        asset = try Self.publicFile(DictateHistoryIO.openAsset(history, id: id, create: create))
        do {
            return try body(asset)
        } catch {
            throw Self.exposed(error)
        }
    }

    /// Moves a bad `meta.json` next to itself. Returns the backup, or the original path when the
    /// rename failed (the file is then left untouched).
    private func setAside(_ folder: Int32, id: String, now: Date) -> URL {
        let directory = historyDir.appendingPathComponent(id, isDirectory: true)
        guard let name = DictateHistoryIO.setAsideMeta(folder, now: now) else {
            return directory.appendingPathComponent("meta.json")
        }
        return directory.appendingPathComponent(name)
    }

    private static func publicFile<T>(_ body: @autoclosure () throws -> T) throws -> T {
        do { return try body() }
        catch { throw exposed(error) }
    }

    private static func exposed(_ error: Error) -> Error {
        guard let failure = error as? DictateHistoryIO.Failure else { return error }
        switch failure {
        case .refused: return DictationAssetRefusal.identity
        case .missing: return CocoaError(.fileNoSuchFile)
        case .io(let message, let code):
            return NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: message])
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

    /// Built-ins, overridden or extended by any regular JSON files in `modes/`.
    public func modes() -> [DictationMode] {
        var modes = DictationMode.builtIns
        guard let store = try? DictateHistoryIO.openStore(root, create: false) else { return modes }
        defer { _ = close(store) }
        guard let modesFD = try? DictateHistoryIO.openModes(store, create: false) else { return modes }
        defer { _ = close(modesFD) }
        guard let names = DictateHistoryIO.childNames(modesFD) else { return modes }
        for name in names.filter({ $0.hasSuffix(".json") }).sorted() {
            let key = String(name.dropLast(".json".count))
            guard DictationAssetID.admits(key), DictateHistoryIO.isRegularFile(modesFD, name: name) else { continue }
            guard let data = DictateHistoryIO.readRegular(modesFD, name: name),
                  let mode = try? Self.decoder().decode(DictationMode.self, from: data), mode.key == key else { continue }
            if let index = modes.firstIndex(where: { $0.key == mode.key }) { modes[index] = mode } else { modes.append(mode) }
        }
        return modes
    }

    public func save(_ mode: DictationMode) throws {
        guard DictationAssetID.admits(mode.key) else { throw DictationAssetRefusal.identity }
        let store = try Self.publicFile(DictateHistoryIO.openStore(root, create: true))
        defer { _ = close(store) }
        let modesFD = try Self.publicFile(DictateHistoryIO.openModes(store, create: true))
        defer { _ = close(modesFD) }
        let encoded = try Self.encoder().encode(mode)
        try Self.publicFile(DictateHistoryIO.writeReplacing(modesFD, name: "\(mode.key).json", data: encoded))
    }

    /// Removes one mode file inside `modes/`. A parent key or a symlink is left where it is.
    public func deleteMode(key: String) {
        guard DictationAssetID.admits(key) else { return }
        guard let store = try? DictateHistoryIO.openStore(root, create: false) else { return }
        defer { _ = close(store) }
        guard let modesFD = try? DictateHistoryIO.openModes(store, create: false) else { return }
        defer { _ = close(modesFD) }
        let fileName = "\(key).json"
        guard DictateHistoryIO.isRegularFile(modesFD, name: fileName) else { return }
        _ = unlinkat(modesFD, fileName, 0)
    }

    public func vocabulary() -> Vocabulary {
        guard let store = try? DictateHistoryIO.openStore(root, create: false) else { return Vocabulary() }
        defer { _ = close(store) }
        guard let data = DictateHistoryIO.readRegular(store, name: "vocabulary.json") else { return Vocabulary() }
        return (try? Self.decoder().decode(Vocabulary.self, from: data)) ?? Vocabulary()
    }

    public func save(_ vocabulary: Vocabulary) throws {
        let store = try Self.publicFile(DictateHistoryIO.openStore(root, create: true))
        defer { _ = close(store) }
        let encoded = try Self.encoder().encode(vocabulary)
        try Self.publicFile(DictateHistoryIO.writeReplacing(store, name: "vocabulary.json", data: encoded))
    }
}

/// Opens `history/<id>`, `modes/`, and `vocabulary.json` from directory descriptors. `O_NOFOLLOW`
/// refuses a symlink at the store folder, child folder, or target file, so a link cannot redirect bytes.
private enum DictateHistoryIO {
    enum Failure: Error {
        case missing
        case refused
        case io(String, Int32)
    }

    enum Meta {
        case absent
        case link
        case unreadable
        case bytes(Data)
    }

    static let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC

    static func openStore(_ root: URL, create: Bool) throws -> Int32 {
        guard root.isFileURL, !root.path.isEmpty, !root.path.utf8.contains(0) else { throw Failure.refused }
        var info = stat()
        if lstat(root.path, &info) == 0 {
            guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { throw Failure.refused }
        } else if create {
            do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
            catch { throw Failure.io("create the dictate store", EIO) }
        }
        let fd = open(root.path, directoryFlags)
        guard fd >= 0 else {
            if errno == ENOENT { throw Failure.missing }
            if errno == ENOTDIR || errno == ELOOP { throw Failure.refused }
            throw Failure.io("open the dictate store", errno)
        }
        return fd
    }

    static func openHistory(_ store: Int32, create: Bool) throws -> Int32 {
        try openChild(store, name: "history", create: create, creating: "create the history folder", opening: "open the history folder")
    }

    static func openModes(_ store: Int32, create: Bool) throws -> Int32 {
        try openChild(store, name: "modes", create: create, creating: "create the modes folder", opening: "open the modes folder")
    }

    static func openAsset(_ history: Int32, id: String, create: Bool) throws -> Int32 {
        guard DictationAssetID.admits(id) else { throw Failure.refused }
        return try openChild(history, name: id, create: create, creating: "create the dictate folder", opening: "open the dictate folder")
    }

    static func isRealDirectory(_ parent: Int32, name: String) -> Bool {
        var info = stat()
        guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return false }
        return (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR)
    }

    static func isRegularFile(_ folder: Int32, name: String) -> Bool {
        var info = stat()
        guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return false }
        return (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
    }

    static func meta(_ folder: Int32) -> Meta {
        var info = stat()
        guard fstatat(folder, "meta.json", &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            return errno == ENOENT ? .absent : .unreadable
        }
        let kind = info.st_mode & mode_t(S_IFMT)
        if kind == mode_t(S_IFLNK) { return .link }
        guard kind == mode_t(S_IFREG) else { return .unreadable }
        guard let data = readRegular(folder, name: "meta.json") else { return .unreadable }
        return .bytes(data)
    }

    static func readRegular(_ folder: Int32, name: String) -> Data? {
        let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { _ = close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return nil }
        guard info.st_size >= 0 else { return nil }
        var data = Data()
        data.reserveCapacity(Int(info.st_size))
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let amount = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return readBytes(file, base, raw.count)
            }
            if amount < 0, errno == EINTR { continue }
            guard amount >= 0 else { return nil }
            if amount == 0 { break }
            data.append(contentsOf: buffer.prefix(amount))
        }
        return data
    }

    static func writeReplacing(_ folder: Int32, name: String, data: Data) throws {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != "..", !name.utf8.contains(0) else { throw Failure.refused }
        try refuseNonRegularDestination(folder, name: name)
        let temporary = ".dictate-\(UUID().uuidString).tmp"
        let file = openat(folder, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw Failure.io("create the dictate file", errno) }
        var opened = true
        do {
            try writeAll(file, data)
            guard fsync(file) == 0 else { throw Failure.io("sync the dictate file", errno) }
            guard close(file) == 0 else { opened = false; throw Failure.io("close the dictate file", errno) }
            opened = false
            try refuseNonRegularDestination(folder, name: name)
            guard renameat(folder, temporary, folder, name) == 0 else { throw Failure.io("place the dictate file", errno) }
            _ = fsync(folder)
        } catch {
            if opened { _ = close(file) }
            _ = unlinkat(folder, temporary, 0)
            throw error
        }
    }

    private static func refuseNonRegularDestination(_ folder: Int32, name: String) throws {
        var info = stat()
        if fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { throw Failure.refused }
        } else if errno != ENOENT {
            throw Failure.refused
        }
    }

    /// Renames `meta.json` to a new `.corrupt` backup in the same folder and restricts it to the owner.
    static func setAsideMeta(_ folder: Int32, now: Date) -> String? {
        let stamp = Int(now.timeIntervalSince1970)
        var name = "meta.json.\(stamp).corrupt"
        var counter = 1
        while entryExists(folder, name) {
            name = "meta.json.\(stamp)-\(counter).corrupt"
            counter += 1
            if counter > 10_000 { return nil }
        }
        guard renameat(folder, "meta.json", folder, name) == 0 else { return nil }
        let file = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        if file >= 0 {
            _ = fchmod(file, mode_t(0o600))
            _ = close(file)
        }
        return name
    }

    static func childNames(_ folder: Int32) -> [String]? {
        let scan = openat(folder, ".", directoryFlags)
        guard scan >= 0 else { return nil }
        guard let directory = fdopendir(scan) else {
            _ = close(scan)
            return nil
        }
        defer { _ = closedir(directory) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { return nil }
                return names
            }
            var bytes = entry.pointee.d_name
            let size = MemoryLayout.size(ofValue: bytes)
            let name = withUnsafePointer(to: &bytes) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: size) { String(cString: $0) }
            }
            if name == "." || name == ".." || name.contains("/") || name.utf8.contains(0) { continue }
            names.append(name)
        }
    }

    static func removeContents(_ folder: Int32) {
        guard let names = childNames(folder) else { return }
        for name in names {
            var info = stat()
            guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            if (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) {
                let child = openat(folder, name, directoryFlags)
                if child >= 0 {
                    removeContents(child)
                    _ = close(child)
                    _ = unlinkat(folder, name, AT_REMOVEDIR)
                } else if errno == ELOOP {
                    _ = unlinkat(folder, name, 0)
                }
            } else {
                _ = unlinkat(folder, name, 0)
            }
        }
    }

    private static func openChild(_ parent: Int32, name: String, create: Bool, creating: String, opening: String) throws -> Int32 {
        if create, mkdirat(parent, name, mode_t(0o700)) != 0, errno != EEXIST {
            throw Failure.io(creating, errno)
        }
        let fd = openat(parent, name, directoryFlags)
        guard fd >= 0 else {
            if errno == ENOENT { throw Failure.missing }
            if errno == ELOOP || errno == ENOTDIR { throw Failure.refused }
            throw Failure.io(opening, errno)
        }
        return fd
    }

    private static func entryExists(_ folder: Int32, _ name: String) -> Bool {
        var info = stat()
        return fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0
    }

    private static func writeAll(_ file: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let amount = writeBytes(file, base.advanced(by: offset), raw.count - offset)
                if amount < 0, errno == EINTR { continue }
                guard amount > 0 else { throw Failure.io("write the dictate file", errno) }
                offset += amount
            }
        }
    }

    private static func readBytes(_ file: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        Darwin.read(file, buffer, count)
        #else
        Glibc.read(file, buffer, count)
        #endif
    }

    private static func writeBytes(_ file: Int32, _ buffer: UnsafeRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        Darwin.write(file, buffer, count)
        #else
        Glibc.write(file, buffer, count)
        #endif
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
