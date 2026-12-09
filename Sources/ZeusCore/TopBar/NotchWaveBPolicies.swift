import Foundation

/// Pure models and parsing for the Notch Up Next music queue drawer.
public enum NotchQueuePolicy {
    public struct Track: Equatable, Sendable, Identifiable {
        public var id: String
        public var index: Int
        public var title: String
        public var artist: String
        public var album: String
        public var durationSeconds: Double

        public init(
            id: String,
            index: Int,
            title: String,
            artist: String,
            album: String = "",
            durationSeconds: Double = 0
        ) {
            self.id = id
            self.index = index
            self.title = title
            self.artist = artist
            self.album = album
            self.durationSeconds = max(0, durationSeconds.isFinite ? durationSeconds : 0)
        }
    }

    /// Parses newline-delimited AppleScript rows formatted as `index\ttitle\tartist\talbum\tduration`.
    public static func parseAppleScriptRows(_ raw: String, limit: Int = 20) -> [Track] {
        guard limit > 0 else { return [] }
        var out: [Track] = []
        for line in raw.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard cols.count >= 3 else { continue }
            let idx = Int(cols[0]) ?? (out.count + 1)
            let title = cols[1]
            let artist = cols[2]
            guard !title.isEmpty else { continue }
            let album = cols.count >= 4 ? cols[3] : ""
            let dur = cols.count >= 5 ? (Double(cols[4]) ?? 0) : 0
            out.append(Track(
                id: "\(idx):\(title.lowercased()):\(artist.lowercased())",
                index: idx,
                title: title,
                artist: artist,
                album: album,
                durationSeconds: dur
            ))
            if out.count >= limit { break }
        }
        return out
    }
}

/// Pure region-watch condition evaluator for Notch Screen Region Watch.
///
/// Launches off (`notch.watchRegion` defaults false, never enabled by import).
public enum NotchWatchPolicy {
    public static let enabledSettingID = "notch.watchRegion"

    public enum Rule: String, CaseIterable, Equatable, Sendable, Codable {
        case changes = "Changes"
        case settles = "Settles"
        case contains = "Contains text"
        case reaches = "Reaches number"

        public static let choices: [String] = allCases.map(\.rawValue)
    }

    public struct Evaluation: Equatable, Sendable {
        public var triggered: Bool
        public var summary: String?
        public var nextSettledCount: Int

        public init(triggered: Bool, summary: String?, nextSettledCount: Int) {
            self.triggered = triggered
            self.summary = summary
            self.nextSettledCount = nextSettledCount
        }
    }

    /// Extracts the first finite floating-point number (ignoring commas/currency symbols) from OCR text.
    public static func extractFirstNumber(from text: String) -> Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: "")
        var token = ""
        var seenDigit = false
        var seenDot = false
        for ch in cleaned {
            if ch.isNumber {
                token.append(ch)
                seenDigit = true
            } else if ch == "." && seenDigit && !seenDot {
                token.append(ch)
                seenDot = true
            } else if ch == "-" && token.isEmpty {
                token.append(ch)
            } else if seenDigit {
                break
            } else {
                token = ""
            }
        }
        guard seenDigit, let val = Double(token), val.isFinite else { return nil }
        return val
    }

    /// Evaluates one periodic sample of a watched screen region against the configured rule.
    public static func evaluate(
        rule: Rule,
        previousHash: UInt64?,
        currentHash: UInt64,
        previousText: String?,
        currentText: String,
        matchText: String,
        thresholdValue: Double?,
        settledCount: Int,
        requiredQuietSamples: Int = 3
    ) -> Evaluation {
        let normalizedCurrent = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPrev = previousText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hashChanged = previousHash != nil && previousHash != currentHash
        let textChanged = normalizedPrev != nil && normalizedPrev != normalizedCurrent

        switch rule {
        case .changes:
            if hashChanged || textChanged {
                let preview = normalizedCurrent.isEmpty ? "Region pixels changed" : String(normalizedCurrent.prefix(60))
                return Evaluation(triggered: true, summary: preview, nextSettledCount: 0)
            }
            return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)

        case .settles:
            guard previousHash != nil else {
                return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)
            }
            if hashChanged || textChanged {
                return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)
            }
            let nextCount = settledCount + 1
            let needed = max(2, requiredQuietSamples)
            if nextCount >= needed {
                let preview = normalizedCurrent.isEmpty ? "Watched region settled" : String(normalizedCurrent.prefix(60))
                return Evaluation(triggered: true, summary: preview, nextSettledCount: nextCount)
            }
            return Evaluation(triggered: false, summary: nil, nextSettledCount: nextCount)

        case .contains:
            let needle = matchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty else {
                return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)
            }
            if normalizedCurrent.localizedCaseInsensitiveContains(needle) {
                return Evaluation(triggered: true, summary: "Matched \"\(needle)\"", nextSettledCount: 0)
            }
            return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)

        case .reaches:
            guard let target = thresholdValue, target.isFinite,
                  let found = extractFirstNumber(from: normalizedCurrent) else {
                return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)
            }
            if found >= target {
                return Evaluation(triggered: true, summary: String(format: "Reached %.2g (target %.2g)", found, target), nextSettledCount: 0)
            }
            return Evaluation(triggered: false, summary: nil, nextSettledCount: 0)
        }
    }
}

/// Pure opt-in scroll/swipe gesture classifier for the Notch surface.
public enum NotchGesturesPolicy {
    public static let enabledSettingID = "notch.gestures"

    public enum Action: Equatable, Sendable {
        case open
        case close
        case nextTab
        case previousTab
        case nextTrack
        case previousTrack
        case none
    }

    public static func classify(
        enabled: Bool,
        deltaX: Double,
        deltaY: Double,
        isOpen: Bool,
        hasActiveMedia: Bool,
        threshold: Double = 18.0
    ) -> Action {
        guard enabled, deltaX.isFinite, deltaY.isFinite else { return .none }
        let absX = abs(deltaX)
        let absY = abs(deltaY)
        guard max(absX, absY) >= threshold else { return .none }
        if absY >= absX {
            if !isOpen && deltaY > 0 { return .open }
            if isOpen && deltaY < 0 { return .close }
            return .none
        }
        if !isOpen {
            guard hasActiveMedia else { return .none }
            return deltaX < 0 ? .nextTrack : .previousTrack
        }
        return deltaX < 0 ? .nextTab : .previousTab
    }
}

/// Pure active-download classifier for tracking in-progress browser and curl downloads in ~/Downloads.
public enum NotchDownloadsProgressPolicy {
    public static let customFolderSettingID = "notch.downloadsFolder"

    public static let inProgressExtensions: Set<String> = [
        "crdownload", "download", "part", "partial", "tmp",
    ]

    public struct ActiveDownload: Equatable, Sendable, Identifiable {
        public var id: String
        public var fileName: String
        public var path: String
        public var bytesWritten: Int64

        public init(id: String, fileName: String, path: String, bytesWritten: Int64) {
            self.id = id
            self.fileName = fileName
            self.path = path
            self.bytesWritten = max(0, bytesWritten)
        }
    }

    public static func isInProgressFile(_ fileName: String) -> Bool {
        guard !fileName.isEmpty, !fileName.hasPrefix(".") else { return false }
        let ext = (fileName as NSString).pathExtension.lowercased()
        return inProgressExtensions.contains(ext)
    }

    /// Strips the temporary download suffix (e.g. `Archive.zip.crdownload` -> `Archive.zip`) for clean display.
    public static func displayName(for fileName: String) -> String {
        let ns = fileName as NSString
        let ext = ns.pathExtension.lowercased()
        if inProgressExtensions.contains(ext) {
            let base = ns.deletingPathExtension
            if !base.isEmpty { return base }
        }
        return fileName
    }
}
