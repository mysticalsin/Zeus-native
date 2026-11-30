import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// How large a chosen chime may be, and how big a decode buffer may be.
public enum ChimeAudioLimits {
    public static let maxFileBytes = 2_000_000
    public static let maxChannels = 2
    public static let minimumSampleRate = 8_000.0
    public static let maximumSampleRate = 96_000.0
    public static let maxSeconds = 2.0

    /// Frames that may be allocated for this header. Nil when the header asks for an unbounded buffer.
    public static func frameCount(headerFrames: Int64, sampleRate: Double, channels: Int) -> Int? {
        guard (1...maxChannels).contains(channels) else { return nil }
        guard sampleRate.isFinite, (minimumSampleRate...maximumSampleRate).contains(sampleRate) else { return nil }
        guard headerFrames > 0 else { return nil }
        let secondsCap = Int64((sampleRate * maxSeconds).rounded(.down))
        guard secondsCap > 0, secondsCap <= 192_000 else { return nil }
        let frames = min(headerFrames, secondsCap)
        let channels64 = Int64(channels)
        guard frames <= Int64(Int.max) / 4 / channels64 else { return nil }
        guard frames * channels64 * 4 <= Int64(maxFileBytes) else { return nil }
        return Int(frames)
    }
}

/// Bytes of a regular file, read from the descriptor that was opened with `O_NOFOLLOW`.
/// A symlink is refused. The size comes from `fstat` on that descriptor, then the read uses the same descriptor.
public enum ChimeFileAccess {
    public enum Problem: Equatable, Error, Sendable {
        case unreadable
        case notRegular
        case tooLarge
    }

    public static func measureRegularFile(at path: String, maxBytes: Int = ChimeAudioLimits.maxFileBytes) -> Result<Int, Problem> {
        switch opened(path, maxBytes: maxBytes) {
        case .success(let file):
            close(file.descriptor)
            return .success(file.bytes)
        case .failure(let problem):
            return .failure(problem)
        }
    }

    public static func readRegularFile(at path: String, maxBytes: Int = ChimeAudioLimits.maxFileBytes) -> Result<Data, Problem> {
        switch opened(path, maxBytes: maxBytes) {
        case .failure(let problem):
            return .failure(problem)
        case .success(let file):
            defer { close(file.descriptor) }
            var data = Data(count: file.bytes)
            var filled = 0
            let complete = data.withUnsafeMutableBytes { raw -> Bool in
                guard let base = raw.baseAddress else { return false }
                while filled < file.bytes {
                    let count = read(file.descriptor, base.advanced(by: filled), file.bytes - filled)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { return false }
                    filled += count
                }
                return true
            }
            guard complete, filled == file.bytes else { return .failure(.unreadable) }
            return .success(data)
        }
    }

    private struct OpenFile {
        var descriptor: Int32
        var bytes: Int
    }

    /// Opens first, then `fstat`s that descriptor. The size is never taken from a path lookup.
    private static func opened(_ path: String, maxBytes: Int) -> Result<OpenFile, Problem> {
        guard maxBytes > 0, maxBytes <= ChimeAudioLimits.maxFileBytes else { return .failure(.tooLarge) }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return .failure(.unreadable) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            close(descriptor)
            return .failure(.unreadable)
        }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            close(descriptor)
            return .failure(.notRegular)
        }
        guard info.st_size > 0 else {
            close(descriptor)
            return .failure(.unreadable)
        }
        guard info.st_size <= Int64(maxBytes) else {
            close(descriptor)
            return .failure(.tooLarge)
        }
        return .success(OpenFile(descriptor: descriptor, bytes: Int(info.st_size)))
    }
}

extension ChimeFileAccess {
    /// Words for a check. The path is not spoken.
    public static func readout(problem: Problem?, note: String = "") -> String {
        ChimeFileReadout.title(problem: problem, note: note)
    }
}

/// Words for a chime-file check.
///
/// The words name the problem that was read. A measured file says Measured.
/// The path is not an argument. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum ChimeFileReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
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

    /// The problem that was read, then the trimmed note. Nil means the file was measured.
    public static func title(problem: ChimeFileAccess.Problem?, note: String = "") -> String {
        let head: String
        switch problem {
        case nil: head = "Measured"
        case .unreadable: head = "Unreadable"
        case .notRegular: head = "Not a file"
        case .tooLarge: head = "Too large"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
