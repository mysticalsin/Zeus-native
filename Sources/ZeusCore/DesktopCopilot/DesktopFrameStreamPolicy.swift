import Foundation

// Pure rules for the persistent desktop frame stream: when it runs, how old a frame may be, what a dirty
// rectangle says about a change, and the click-time recheck. The stream itself (ScreenCaptureKit) lives in the
// app target; everything here is plain values so it runs on a fake clock with scripted frames.

/// A position in the stream: which run of the stream (every restart is a new session) and the frame number
/// within it. Dirty rectangles can only be compared inside one session.
public struct DesktopFrameMark: Equatable, Hashable, Sendable {
    public var session: Int
    public var sequence: UInt64

    public init(session: Int, sequence: UInt64) {
        self.session = session
        self.sequence = sequence
    }

    public static let none = DesktopFrameMark(session: 0, sequence: 0)
}

/// What the stream knows about one delivered frame, without the pixels.
public struct DesktopFrameEvent: Equatable, Sendable {
    public var mark: DesktopFrameMark
    /// When the content changed, on the host's monotonic clock.
    public var atMs: Double
    /// Regions that changed since the previous frame, in frame pixels. Never empty for a delivered frame.
    public var dirtyRects: [DesktopRect]
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(mark: DesktopFrameMark, atMs: Double, dirtyRects: [DesktopRect], pixelWidth: Int, pixelHeight: Int) {
        self.mark = mark
        self.atMs = atMs
        self.dirtyRects = dirtyRects
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// Everything that changed since a mark. `continuous` is false when the stream restarted or the history ran
/// out in between: then nothing can be inferred from the rectangles and the pixels must be compared.
public struct DesktopFrameChanges: Equatable, Sendable {
    public var latest: DesktopFrameMark
    public var dirtyRects: [DesktopRect]
    public var continuous: Bool
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(latest: DesktopFrameMark, dirtyRects: [DesktopRect], continuous: Bool, pixelWidth: Int, pixelHeight: Int) {
        self.latest = latest
        self.dirtyRects = dirtyRects
        self.continuous = continuous
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// Frames carry an age: a frame older than the limit is refused rather than acted on. The stream only delivers
/// frames when the screen changes, so the age is measured from the last time the stream CONFIRMED the frame
/// still shows the screen (an idle tick counts), not from when its pixels last changed.
public enum DesktopFrameFreshness {
    /// Longest a frame may go unconfirmed before it is refused.
    public static let defaultMaxAgeMs: Double = 250

    public static func isFresh(confirmedAtMs: Double, nowMs: Double, maxAgeMs: Double = defaultMaxAgeMs) -> Bool {
        let age = nowMs - confirmedAtMs
        return age >= 0 ? age <= maxAgeMs : true
    }
}

/// What a set of dirty rectangles says about a change.
public enum DesktopDirtyRects {
    /// A change at least this share of the frame is a real screen change; no pixel compare needed. Below it the
    /// change could be a caret blink or a clock, so the pixels decide. About 650 px on a 1440 x 900 display.
    public static let decisiveFraction = 0.0005

    /// Share of the frame the rectangles cover (rectangles added up, capped at 1).
    public static func coveredFraction(_ rects: [DesktopRect], pixelWidth: Int, pixelHeight: Int) -> Double {
        let total = Double(pixelWidth) * Double(pixelHeight)
        guard total > 0 else { return 0 }
        let covered = rects.reduce(0.0) { $0 + max(0, $1.width) * max(0, $1.height) }
        return min(1, covered / total)
    }

    public static func intersects(_ rects: [DesktopRect], _ region: DesktopRect) -> Bool {
        rects.contains { overlaps($0, region) }
    }

    public static func overlaps(_ a: DesktopRect, _ b: DesktopRect) -> Bool {
        a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0
            && a.x < b.x + b.width && b.x < a.x + a.width
            && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// The smallest rectangle holding every input, clamped to the frame. `nil` for no rectangles.
    public static func bounds(_ rects: [DesktopRect], pixelWidth: Int, pixelHeight: Int) -> DesktopRect? {
        guard let first = rects.first else { return nil }
        var minX = first.x, minY = first.y, maxX = first.x + first.width, maxY = first.y + first.height
        for rect in rects.dropFirst() {
            minX = min(minX, rect.x)
            minY = min(minY, rect.y)
            maxX = max(maxX, rect.x + rect.width)
            maxY = max(maxY, rect.y + rect.height)
        }
        minX = max(0, minX); minY = max(0, minY)
        maxX = min(Double(pixelWidth), maxX); maxY = min(Double(pixelHeight), maxY)
        guard maxX > minX, maxY > minY else { return nil }
        return DesktopRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// When the frame stream runs. Starts only when the agent routes a desktop run (`sessionStart`) or a step runs
/// (`runStarted`); keeps running while a run is active; stops 10 s after the run ends; stops at once when a
/// review card opens and stays off until it closes, which preserves the rule that nothing is captured while the
/// user reviews an action. A key press or a wake from sleep never starts it.
public struct DesktopFrameStreamLifecycle: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case sessionStart
        case runStarted, runEnded
        case reviewOpened, reviewClosed
        /// ScreenCaptureKit ended the stream by itself (a display change, a system stop).
        case systemStopped
        /// A frame read needs the stream. Starts it only if a run or a routed session still wants it.
        case frameNeeded
        /// The routed session is over (the agent finished or cancelled the run).
        case sessionEnd
    }

    public enum Command: Equatable, Sendable {
        case none, start, stop
    }

    /// How long the stream outlives the end of a run (or a routed session that never ran a step).
    public static let idleStopMs: Double = 10_000

    public private(set) var isRunning = false
    public private(set) var isReviewOpen = false
    public private(set) var isRunActive = false
    /// When the stream stops if nothing else happens, or `nil` while a run is active (or nothing is wanted).
    public private(set) var stopAtMs: Double?
    private var isWanted = false

    public init() {}

    /// Applies an event and returns what the owner must do. `isRunning` already reflects the command.
    public mutating func handle(_ event: Event, nowMs: Double) -> Command {
        switch event {
        case .sessionStart:
            isWanted = true
            if !isRunActive { stopAtMs = nowMs + Self.idleStopMs }
            return startIfAllowed()
        case .runStarted:
            isWanted = true
            isRunActive = true
            stopAtMs = nil
            return startIfAllowed()
        case .runEnded:
            isRunActive = false
            stopAtMs = isWanted ? nowMs + Self.idleStopMs : nil
            return .none
        case .reviewOpened:
            isReviewOpen = true
            return stopNow()
        case .reviewClosed:
            isReviewOpen = false
            return isWanted ? startIfAllowed() : .none
        case .systemStopped:
            isRunning = false
            return .none
        case .frameNeeded:
            return isWanted ? startIfAllowed() : .none
        case .sessionEnd:
            return .none
        }
    }

    /// Call when the clock reaches `stopAtMs`, or any time. Stops an idle stream.
    public mutating func tick(nowMs: Double) -> Command {
        guard let stopAtMs, nowMs >= stopAtMs, !isRunActive else { return .none }
        isWanted = false
        self.stopAtMs = nil
        return stopNow()
    }

    private mutating func startIfAllowed() -> Command {
        guard !isRunning, !isReviewOpen else { return .none }
        isRunning = true
        return .start
    }

    private mutating func stopNow() -> Command {
        guard isRunning else { return .none }
        isRunning = false
        return .stop
    }
}

/// Who the target belonged to when it was observed, to compare at click time. `targetOwnerProcessID` is the app
/// that owns the topmost window under the target point, Zeus's own windows excluded. A `nil` part was not known,
/// and an unknown part is never compared.
public struct DesktopTargetIdentity: Equatable, Sendable {
    public var targetOwnerProcessID: Int32?
    public var focusedElementIdentity: Int?

    public init(targetOwnerProcessID: Int32? = nil, focusedElementIdentity: Int? = nil) {
        self.targetOwnerProcessID = targetOwnerProcessID
        self.focusedElementIdentity = focusedElementIdentity
    }
}

/// G5, the click-time recheck: just before an input, the target must still look and belong the way it did when
/// it was observed. Any difference refuses the step, and the agent re-observes instead of clicking blind.
public enum DesktopClickRecheck {
    public enum Reason: Equatable, Sendable {
        case noCurrentFrame
        case targetAppChanged
        case focusChanged
        case patchChanged
    }

    public enum Verdict: Equatable, Sendable {
        case proceed
        case refuse(Reason)
    }

    /// How the pixel patch around the target compares with the observed frame.
    public enum Patch: Equatable, Sendable {
        /// The pixels were compared.
        case compared(DesktopFrameCompare.Result)
        /// No current frame could be had (stale, stopped or refused).
        case noFrame
    }

    public static func evaluate(observed: DesktopTargetIdentity, current: DesktopTargetIdentity, patch: Patch) -> Verdict {
        if patch == .noFrame { return .refuse(.noCurrentFrame) }
        if let was = observed.targetOwnerProcessID, let now = current.targetOwnerProcessID, was != now {
            return .refuse(.targetAppChanged)
        }
        if let was = observed.focusedElementIdentity, let now = current.focusedElementIdentity, was != now {
            return .refuse(.focusChanged)
        }
        if case .compared(let result) = patch, result == .different { return .refuse(.patchChanged) }
        return .proceed
    }
}

/// Pixels of one region as RGBA8, for comparing without a framework in the way.
public struct DesktopPixelPlane: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }
}

/// Region hash first, then a full-resolution compare. The compare never downscales: a change that covers a
/// few dozen pixels of a 1920 px frame is as visible to it as one on a small crop.
public enum DesktopFrameCompare {
    public enum Result: Equatable, Sendable {
        /// The region hashes match: nothing differs, and no pixel was compared.
        case identical
        /// Different bytes, but within the click-patch tolerance (JPEG-free noise, a blinking caret).
        case similar
        /// Different beyond the tolerance.
        case different

        public var isSameEnough: Bool { self != .different }
    }

    /// 64-bit hash of the plane's bytes, eight at a time.
    public static func regionHash(_ plane: DesktopPixelPlane) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        let prime: UInt64 = 0x0000_0100_0000_01b3
        plane.rgba.withUnsafeBytes { raw in
            var offset = 0
            while offset + 8 <= raw.count {
                hash = (hash ^ raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) &* prime
                offset += 8
            }
            while offset < raw.count {
                hash = (hash ^ UInt64(raw[offset])) &* prime
                offset += 1
            }
        }
        return hash ^ UInt64(plane.width) << 32 ^ UInt64(plane.height)
    }

    public static func compare(old: DesktopPixelPlane, new: DesktopPixelPlane) -> Result {
        guard old.width == new.width, old.height == new.height else { return .different }
        if regionHash(old) == regionHash(new) { return .identical }
        let similar = DesktopPatchCompare.matches(oldRGBA: old.rgba, newRGBA: new.rgba, width: old.width, height: old.height)
        return similar ? .similar : .different
    }
}

extension DesktopDirtyRects {
    /// A change this share of the frame is broad (a page, a window, a scroll), not a caret or a clock.
    public static let broadFraction = 0.05

    /// Whether a change is decisive enough to end verification at once: it touches the click patch, or it covers
    /// a broad share of the frame. `patch` is `nil` for a step with no click target.
    public static func isDecisive(_ rects: [DesktopRect], pixelWidth: Int, pixelHeight: Int, patch: DesktopRect?) -> Bool {
        guard !rects.isEmpty else { return false }
        if let patch, intersects(rects, patch) { return true }
        return coveredFraction(rects, pixelWidth: pixelWidth, pixelHeight: pixelHeight) >= broadFraction
    }
}

/// One on-screen window as the window server lists it.
public struct DesktopWindowInfo: Equatable, Sendable {
    public var ownerProcessID: Int32
    /// In Quartz space.
    public var bounds: DesktopRect
    public var layer: Int
    public var alpha: Double

    public init(ownerProcessID: Int32, bounds: DesktopRect, layer: Int = 0, alpha: Double = 1) {
        self.ownerProcessID = ownerProcessID
        self.bounds = bounds
        self.layer = layer
        self.alpha = alpha
    }
}

/// Which app owns what is on screen at a point. Zeus's own windows are not in a stream frame, so they never
/// count: the target is whoever is visible beneath them.
public enum DesktopWindowHitTest {
    /// `windows` is front to back, as the window server returns them.
    public static func topmostOwner(at point: DesktopPoint, windows: [DesktopWindowInfo], excludingProcessID: Int32, displayBounds: [DesktopRect] = []) -> Int32? {
        windows.first { window in
            window.ownerProcessID != excludingProcessID
                && window.alpha > 0
                && window.layer >= 0
                && point.x >= window.bounds.x && point.x < window.bounds.x + window.bounds.width
                && point.y >= window.bounds.y && point.y < window.bounds.y + window.bounds.height
        }?.ownerProcessID
    }
}

/// Whether the persistent stream may start at all.
public enum DesktopFrameStreamStartRule {
    public enum Refusal: Equatable, Sendable {
        case copilotOff
        case noScreenPermission
        /// Zeus is not among the shareable applications, so its own windows could not be left out of a frame.
        case zeusNotShareable
    }

    /// `shareableProcessIDs` is `nil` until the shareable content is known.
    public static func refusal(
        copilotEnabled: Bool,
        hasScreenPermission: Bool,
        ownProcessID: Int32,
        shareableProcessIDs: [Int32]?
    ) -> Refusal? {
        if !copilotEnabled { return .copilotOff }
        if !hasScreenPermission { return .noScreenPermission }
        if let shareableProcessIDs, !shareableProcessIDs.contains(ownProcessID) { return .zeusNotShareable }
        return nil
    }
}


/// What the end of a settle says about the action. Stub for the red tests.
public enum DesktopChangeVerdict {
    public static func screenChanged(sawChange: Bool, compare: DesktopFrameCompare.Result?) -> Bool { sawChange }
    public static func compareRegion(events: [DesktopFrameEvent], inputSession: Int) -> DesktopRect? {
        guard let last = events.last else { return nil }
        return DesktopDirtyRects.bounds(events.flatMap(\.dirtyRects), pixelWidth: last.pixelWidth, pixelHeight: last.pixelHeight)
    }
}


/// Which display a point belongs to. Stub for the red tests.
public enum DesktopDisplayChoice {
    public static func index(containing point: DesktopPoint, in displays: [DesktopRect]) -> Int? {
        displays.isEmpty ? nil : 0
    }
}
