import Foundation

/// Control+Option hold-to-talk, as a pure state machine.
///
/// Input is a modifier set plus a timestamp (a `flagsChanged` chord, not a key). Output is
/// begin/end for the existing voice pipeline, plus when to preload and when the debounce timer
/// should fire. Option alone never matches, so typing special characters is left alone.
///
/// Cue pairing: a hold that ends or is cancelled before `debounce` plays neither cue. A hold that
/// begins plays the start cue once; the matching release plays the end cue once, and a cancel
/// after begin plays the end cue once as well (the voice turn is aborted, not sent).
public struct TalkHold: Equatable, Sendable {
    public static let debounce: TimeInterval = 0.15

    public enum Phase: Equatable, Sendable {
        case idle
        case pending(since: TimeInterval)
        case talking
    }

    public enum Signal: Equatable, Sendable {
        /// Both modifiers are down. Cache the cues during the debounce so begin is not waiting on disk.
        case preload
        case schedule(at: TimeInterval)
        case cancelSchedule
        /// Debounce elapsed while Control+Option was still held.
        case begin
        /// A modifier was released after begin. Send the turn and play the end cue.
        case end
        /// Another key joined after begin. Do not send; still play the end cue so the pair closes.
        case abort
    }

    public private(set) var phase: Phase = .idle
    /// After a cancel, the chord is still physically down. Do not start again until it has been released.
    private var suppressUntilRelease = false

    public init() {}

    /// `flagsChanged`. Exact Control+Option arms the hold. Anything else, including Option alone,
    /// releases it. A chord that already included Shift, Command, or Function, or a hold that
    /// has left the exact pair, stays down until Control and Option are both up.
    public mutating func flags(_ modifiers: TalkModifiers, at time: TimeInterval) -> [Signal] {
        let pairTouch = modifiers.contains(.control) || modifiers.contains(.option)
        if suppressUntilRelease {
            guard !pairTouch else { return [] }
            suppressUntilRelease = false
        }
        let exact = modifiers == .controlOption
        let foreign = !modifiers.intersection([.shift, .command, .function]).isEmpty
        if foreign && pairTouch {
            return finish(modifiers, abortTalk: true)
        }
        switch phase {
        case .idle:
            guard exact else { return [] }
            phase = .pending(since: time)
            return [.preload, .schedule(at: time + Self.debounce)]
        case .pending:
            guard !exact else { return [] }
            return finish(modifiers, abortTalk: false)
        case .talking:
            guard !exact else { return [] }
            return finish(modifiers, abortTalk: foreign)
        }
    }

    /// Leave a pending or open hold. A foreign modifier aborts the turn. Control or Option
    /// still down keeps the next exact chord from arming.
    private mutating func finish(_ modifiers: TalkModifiers, abortTalk: Bool) -> [Signal] {
        let was = phase
        phase = .idle
        if modifiers.contains(.control) || modifiers.contains(.option) {
            suppressUntilRelease = true
        }
        switch was {
        case .idle:
            return []
        case .pending:
            return [.cancelSchedule]
        case .talking:
            return [abortTalk ? .abort : .end]
        }
    }

    /// The debounce timer. Begins only if Control+Option is still the pending chord.
    public mutating func advance(at time: TimeInterval) -> [Signal] {
        guard case .pending(let since) = phase else { return [] }
        guard time + 0.000_001 >= since + Self.debounce else { return [] }
        phase = .talking
        return [.begin]
    }

    /// A key joined the chord, VoiceOver took the modifiers, or the hold was abandoned.
    /// Before begin: neither cue. After begin: one end cue, and the turn is not sent.
    public mutating func cancel() -> [Signal] {
        suppressUntilRelease = true
        switch phase {
        case .idle:
            return []
        case .pending:
            phase = .idle
            return [.cancelSchedule]
        case .talking:
            phase = .idle
            return [.abort]
        }
    }
}

/// Modifier flags the hold machine understands. Distinct from `ShortcutModifiers` so the machine
/// stays free of AppKit and of the other shortcut bindings.
public struct TalkModifiers: OptionSet, Equatable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let control = TalkModifiers(rawValue: 1)
    public static let option = TalkModifiers(rawValue: 2)
    public static let shift = TalkModifiers(rawValue: 4)
    public static let command = TalkModifiers(rawValue: 8)
    public static let function = TalkModifiers(rawValue: 16)

    public static let controlOption: TalkModifiers = [.control, .option]
}

public enum TalkCueKind: String, Equatable, Sendable {
    case start
    case end
}

public enum TalkCueSource: Equatable, Sendable {
    /// An absolute file read at runtime (bundled copy preferred, Superwhisper install as fallback).
    case file(String)
    case system(String)
}

/// The two talk / Murmur Cmd-hold cues. Prefer the Superwhisper Classic files bundled under
/// Sounds/ (StartClassic.m4a / StopClassic.m4a) so Zeus works without a Superwhisper path;
/// fall back to the installed Superwhisper.app resources when the bundle copy is missing.
public enum TalkCueFiles {
    public static let startFileName = "StartClassic.m4a"
    public static let endFileName = "StopClassic.m4a"
    /// External Superwhisper install (fallback when the bundled copy is absent).
    public static let startPath = "/Applications/superwhisper.app/Contents/Resources/StartClassic.m4a"
    public static let endPath = "/Applications/superwhisper.app/Contents/Resources/StopClassic.m4a"
    /// Neutral macOS sound used when a file is missing or unreadable. Logged by the player.
    public static let fallbackSystemSound = "Tink"

    public static func fileName(_ kind: TalkCueKind) -> String {
        switch kind {
        case .start: startFileName
        case .end: endFileName
        }
    }

    /// The file shipped in this repo (`Sources/Zeus/Sounds/StartClassic.m4a` and `StopClassic.m4a`).
    /// Present in a checkout. An installed app uses the copied resource bundle instead.
    public static func productSoundsFile(_ kind: TalkCueKind) -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Zeus/Sounds")
            .appendingPathComponent(fileName(kind))
            .path
    }

    /// Candidate absolute paths: Zeus Sounds bundle layouts, then the checkout file, then Superwhisper.app.
    public static func candidates(_ kind: TalkCueKind) -> [String] {
        let file = fileName(kind)
        var out: [String] = []
        if let resource = Bundle.main.resourceURL {
            out.append(resource.appendingPathComponent("Sounds/\(file)").path)
            out.append(resource.appendingPathComponent("Zeus_Zeus.bundle/Contents/Resources/Sounds/\(file)").path)
        }
        out.append(Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Zeus_Zeus.bundle/Contents/Resources/Sounds/\(file)").path)
        out.append(productSoundsFile(kind))
        out.append(kind == .start ? startPath : endPath)
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    public static func path(_ kind: TalkCueKind) -> String {
        let approved = candidates(kind)
        for candidate in approved where mayOpen(candidate, approved: approved, isRegularFile: regularFile, resolvedPath: resolvedFile) {
            return candidate
        }
        return kind == .start ? startPath : endPath
    }

    private static func regularFile(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    private static func resolvedFile(_ path: String) -> String? {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    public static func resolve(_ kind: TalkCueKind, readable: (String) -> Bool,
                               isRegularFile: (String) -> Bool = { _ in true },
                               resolvedPath: ((String) -> String?)? = nil) -> TalkCueSource {
        let approved = candidates(kind)
        let resolved = resolvedPath ?? { $0 }
        for candidate in approved where readable(candidate) {
            guard CueFileAdmission.admits(path: candidate, approved: approved,
                                          isRegularFile: isRegularFile, resolvedPath: resolved) else { continue }
            return .file(candidate)
        }
        return .system(fallbackSystemSound)
    }

    /// The cue opens only when `path` is one exact member of `approved`, a regular file, and
    /// its resolved path is that same path.
    public static func mayOpen(_ path: String, approved: [String]? = nil, isRegularFile: (String) -> Bool,
                               resolvedPath: (String) -> String?) -> Bool {
        let list = approved ?? (candidates(.start) + candidates(.end))
        return CueFileAdmission.admits(path: path, approved: list,
                                       isRegularFile: isRegularFile, resolvedPath: resolvedPath)
    }
}

/// A talk or Murmur cue file may be opened only as one exact approved path.
/// A URL, a backslash, an empty segment, a `.` segment, a `..` segment, a directory,
/// or a symlink whose target is a different path is refused.
public enum CueFileAdmission {
    public static func admits(path: String, approved: [String], isRegularFile: (String) -> Bool,
                              resolvedPath: (String) -> String?) -> Bool {
        guard approved.contains(path) else { return false }
        guard path.hasPrefix("/") else { return false }
        if path.contains("\u{0000}") || path.contains("\\") || path.lowercased().contains("://") { return false }
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.first == "" else { return false }
        parts.removeFirst()
        if parts.isEmpty || parts.contains("") || parts.contains(".") || parts.contains("..") { return false }
        guard isRegularFile(path) else { return false }
        guard let resolved = resolvedPath(path), resolved == path, approved.contains(resolved) else { return false }
        return true
    }
}

public struct TalkCuePlay: Equatable, Sendable {
    public var kind: TalkCueKind
    public var source: TalkCueSource

    public init(kind: TalkCueKind, source: TalkCueSource) {
        self.kind = kind
        self.source = source
    }
}

/// What one hold would play. Reduce Motion is accepted and ignored: cues are not animation.
public struct TalkRehearsal: Sendable {
    public private(set) var hold = TalkHold()
    public private(set) var plays: [TalkCuePlay] = []
    /// `.end` sends the turn. `.abort` closes the cue and leaves the turn unsent.
    public private(set) var closures: [TalkHold.Signal] = []
    public private(set) var preloaded = false
    public var fileIsReadable: @Sendable (String) -> Bool

    public init(fileIsReadable: @escaping @Sendable (String) -> Bool = { _ in true }) {
        self.fileIsReadable = fileIsReadable
    }

    /// Audio is not motion. The flag is part of the signature so a caller cannot gate the cue on it.
    public static func playsAudio(reduceMotion: Bool) -> Bool {
        _ = reduceMotion
        return true
    }

    public mutating func flags(_ modifiers: TalkModifiers, at time: TimeInterval, reduceMotion: Bool = false) {
        _ = reduceMotion
        apply(hold.flags(modifiers, at: time))
    }

    public mutating func advance(at time: TimeInterval, reduceMotion: Bool = false) {
        _ = reduceMotion
        apply(hold.advance(at: time))
    }

    public mutating func cancel(reduceMotion: Bool = false) {
        _ = reduceMotion
        apply(hold.cancel())
    }

    private mutating func apply(_ signals: [TalkHold.Signal]) {
        for signal in signals {
            switch signal {
            case .preload:
                preloaded = true
            case .schedule, .cancelSchedule:
                break
            case .begin:
                plays.append(TalkCuePlay(kind: .start, source: TalkCueFiles.resolve(.start, readable: fileIsReadable)))
            case .end, .abort:
                closures.append(signal)
                plays.append(TalkCuePlay(kind: .end, source: TalkCueFiles.resolve(.end, readable: fileIsReadable)))
            }
        }
    }
}
