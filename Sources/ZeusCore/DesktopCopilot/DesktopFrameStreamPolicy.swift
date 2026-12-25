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
    /// Regions that changed since the previous frame, in frame pixels. The first frame of a session covers the
    /// whole frame. Empty on a later frame means the stream did not say where: unknown, never "everything".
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

/// Frames carry an age: a frame older than the limit is refused rather than acted on. The stream only delivers
/// frames when the screen changes, so the age is measured from the last time the stream CONFIRMED the frame
/// still shows the screen (an idle tick counts), not from when its pixels last changed.
public enum DesktopFrameFreshness {
    /// Longest a frame may go unconfirmed before it is refused.
    public static let defaultMaxAgeMs: Double = 250

    public static func isFresh(confirmedAtMs: Double, nowMs: Double, maxAgeMs: Double = defaultMaxAgeMs) -> Bool {
        guard confirmedAtMs.isFinite, nowMs.isFinite, maxAgeMs.isFinite, maxAgeMs >= 0 else { return false }
        let age = nowMs - confirmedAtMs
        return age >= 0 ? age <= maxAgeMs : age >= -1_000
    }
}

/// What a set of dirty rectangles says about a change.
public enum DesktopDirtyRects {
    public static func intersects(_ rects: [DesktopRect], _ region: DesktopRect) -> Bool {
        rects.contains { overlaps($0, region) }
    }

    public static func overlaps(_ a: DesktopRect, _ b: DesktopRect) -> Bool {
        a.x.isFinite && a.y.isFinite && a.width.isFinite && a.height.isFinite
            && b.x.isFinite && b.y.isFinite && b.width.isFinite && b.height.isFinite
            && a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0
            && a.x < b.x + b.width && b.x < a.x + a.width
            && a.y < b.y + b.height && b.y < a.y + a.height
    }

    /// The smallest rectangle holding every input, clamped to the frame. `nil` for no rectangles.
    public static func bounds(_ rects: [DesktopRect], pixelWidth: Int, pixelHeight: Int) -> DesktopRect? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        var foundValid = false
        for rect in rects {
            guard rect.x.isFinite, rect.y.isFinite, rect.width.isFinite, rect.height.isFinite,
                  rect.width > 0, rect.height > 0 else { continue }
            minX = min(minX, rect.x)
            minY = min(minY, rect.y)
            maxX = max(maxX, rect.x + rect.width)
            maxY = max(maxY, rect.y + rect.height)
            foundValid = true
        }
        guard foundValid else { return nil }
        minX = max(0, minX); minY = max(0, minY)
        maxX = min(Double(pixelWidth), maxX); maxY = min(Double(pixelHeight), maxY)
        guard maxX > minX, maxY > minY else { return nil }
        return DesktopRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// When the frame stream runs. Starts only when the agent routes a desktop run (`sessionStart`) or a step runs
/// (`runStarted`); keeps running for the whole routed session (the agent waiting on the model is not idle) and
/// while a step runs; stops 10 s after the session and the step have ended; stops at once when a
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

    /// How long the stream outlives the end of the session (and of its last step).
    public static let idleStopMs: Double = 10_000

    public private(set) var isRunning = false
    public private(set) var isReviewOpen = false
    public private(set) var isRunActive = false
    public private(set) var isSessionActive = false
    /// When the stream stops if nothing else happens, or `nil` while a session or step is active (or nothing is wanted).
    public private(set) var stopAtMs: Double?
    public private(set) var isWanted = false

    public init() {}

    /// Applies an event and returns what the owner must do. `isRunning` already reflects the command.
    public mutating func handle(_ event: Event, nowMs: Double) -> Command {
        switch event {
        case .sessionStart:
            isWanted = true
            isSessionActive = true
            stopAtMs = nil
            return startIfAllowed()
        case .runStarted:
            isWanted = true
            isRunActive = true
            stopAtMs = nil
            return startIfAllowed()
        case .runEnded:
            isRunActive = false
            armIdleStop(nowMs: nowMs)
            return .none
        case .reviewOpened:
            isReviewOpen = true
            return stopNow()
        case .reviewClosed:
            isReviewOpen = false
            if expireOverdueIdle(nowMs: nowMs) { return .none }
            return isWanted ? startIfAllowed() : .none
        case .systemStopped:
            isRunning = false
            return .none
        case .frameNeeded:
            if expireOverdueIdle(nowMs: nowMs) { return .none }
            return isWanted ? startIfAllowed() : .none
        case .sessionEnd:
            isSessionActive = false
            armIdleStop(nowMs: nowMs)
            return .none
        }
    }

    /// Expires an idle stream once the clock reaches `stopAtMs`, reporting both the stream command and whether
    /// an idle deadline actually expired (even if the stream was already paused by a review card or system stop).
    public mutating func expireIdle(nowMs: Double) -> (command: Command, expired: Bool) {
        guard let stopAtMs, nowMs >= stopAtMs, !isRunActive, !isSessionActive else { return (.none, false) }
        isWanted = false
        self.stopAtMs = nil
        return (stopNow(), true)
    }

    /// Call when the clock reaches `stopAtMs`, or any time. Stops an idle stream.
    public mutating func tick(nowMs: Double) -> Command {
        expireIdle(nowMs: nowMs).command
    }

    private mutating func expireOverdueIdle(nowMs: Double) -> Bool {
        guard let stopAtMs, nowMs >= stopAtMs, !isRunActive, !isSessionActive else { return false }
        isWanted = false
        self.stopAtMs = nil
        return true
    }

    /// The idle clock runs only once nothing holds the stream: no routed session and no step in flight.
    private mutating func armIdleStop(nowMs: Double) {
        stopAtMs = isWanted && !isRunActive && !isSessionActive ? nowMs + Self.idleStopMs : nil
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
        case targetAppChanged
        case focusChanged
        case patchChanged
    }

    public enum Verdict: Equatable, Sendable {
        case proceed
        case refuse(Reason)
    }

    /// `patch` is how the pixel patch around the target compares with the observed frame.
    public static func evaluate(observed: DesktopTargetIdentity, current: DesktopTargetIdentity, patch: DesktopFrameCompare.Result) -> Verdict {
        if let was = observed.targetOwnerProcessID, let now = current.targetOwnerProcessID, was != now {
            return .refuse(.targetAppChanged)
        }
        if let was = observed.focusedElementIdentity, let now = current.focusedElementIdentity, was != now {
            return .refuse(.focusChanged)
        }
        if patch == .different { return .refuse(.patchChanged) }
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
        let wBits = UInt64(bitPattern: Int64(plane.width))
        let hBits = UInt64(bitPattern: Int64(plane.height))
        return hash ^ (wBits &<< 32) ^ hBits
    }

    public static func compare(old: DesktopPixelPlane, new: DesktopPixelPlane) -> Result {
        guard old.width > 0, old.height > 0,
              old.width == new.width, old.height == new.height else { return .different }
        let (pixels, pixelOverflow) = old.width.multipliedReportingOverflow(by: old.height)
        let (expectedBytes, byteOverflow) = pixels.multipliedReportingOverflow(by: 4)
        guard !pixelOverflow, !byteOverflow,
              old.rgba.count == expectedBytes,
              new.rgba.count == expectedBytes else { return .different }
        if regionHash(old) == regionHash(new) { return .identical }
        let similar = DesktopPatchCompare.matches(oldRGBA: old.rgba, newRGBA: new.rgba, width: old.width, height: old.height)
        return similar ? .similar : .different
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
/// count: the target is whoever is visible beneath them. Only ordinary windows (layer 0) can own a point: the
/// menu bar, Dock, status items and other apps' overlays sit on other layers. A window that covers a whole
/// display never owns a point either, since a transparent full-screen overlay looks exactly like one. The
/// price is that a true full-screen app reads as "no owner", which is never compared (its pixels still are).
public enum DesktopWindowHitTest {
    /// `windows` is front to back, as the window server returns them. `displayBounds` are every display in
    /// Quartz space; without them no window is treated as an overlay by size.
    public static func topmostOwner(at point: DesktopPoint, windows: [DesktopWindowInfo], excludingProcessID: Int32, displayBounds: [DesktopRect] = []) -> Int32? {
        windows.first { window in
            window.ownerProcessID != excludingProcessID
                && window.alpha > 0
                && window.layer == 0
                && !coversAWholeDisplay(window.bounds, displays: displayBounds)
                && point.x >= window.bounds.x && point.x < window.bounds.x + window.bounds.width
                && point.y >= window.bounds.y && point.y < window.bounds.y + window.bounds.height
        }?.ownerProcessID
    }

    private static func coversAWholeDisplay(_ bounds: DesktopRect, displays: [DesktopRect]) -> Bool {
        displays.contains { display in
            bounds.x <= display.x && bounds.y <= display.y
                && bounds.x + bounds.width >= display.x + display.width
                && bounds.y + bounds.height >= display.y + display.height
        }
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


/// What the end of a settle says about the action. Dirty rectangles say where to look, never whether the action
/// worked: background video, a caret, or a press flash that goes back all dirty the stream. The pixels decide.
public enum DesktopChangeVerdict {
    /// `sawChange`: the settle saw the screen change after the input. `compare`: the baseline against the
    /// settled screen over `compareRegion`, or `nil` when there was nothing to compare with (no baseline, no
    /// frame), in which case the stream's report stands.
    public static func screenChanged(sawChange: Bool, compare: DesktopFrameCompare.Result?) -> Bool {
        guard sawChange else { return false }
        guard let compare else { return true }
        return compare == .different
    }

    /// The part of the frame to compare: everything the stream reported changed. `nil` means the whole frame:
    /// a frame with no rectangles (unknown), a resolution change mid-window, or one from another session (a
    /// restart's first frame covers the screen whether or not anything changed), proves nothing about where.
    public static func compareRegion(events: [DesktopFrameEvent], inputSession: Int) -> DesktopRect? {
        guard let last = events.last,
              last.pixelWidth > 0, last.pixelHeight > 0,
              events.allSatisfy({
                  $0.mark.session == inputSession
                      && !$0.dirtyRects.isEmpty
                      && $0.pixelWidth == last.pixelWidth
                      && $0.pixelHeight == last.pixelHeight
              }) else { return nil }
        return DesktopDirtyRects.bounds(events.flatMap(\.dirtyRects), pixelWidth: last.pixelWidth, pixelHeight: last.pixelHeight)
    }
}

/// Which display a point belongs to, so a one-shot capture takes the display the stream would follow.
public enum DesktopDisplayChoice {
    public static func index(containing point: DesktopPoint, in displays: [DesktopRect]) -> Int? {
        displays.firstIndex { point.x >= $0.x && point.x < $0.x + $0.width && point.y >= $0.y && point.y < $0.y + $0.height }
    }
}

/// What to do with a stream start once ScreenCaptureKit has answered, and whether a stop belongs to the stream that
/// is running. A stop followed by a new want during the answer ends the session the start belongs to; a late stop
/// from a replaced stream says nothing about the one running now.
public enum DesktopFrameStreamStartVerdict: Equatable, Sendable {
    /// Use the stream that just started.
    case keep
    /// Nothing wants a stream any more: stop it and end the session.
    case stop
    /// Something wants one again but this stream's session is gone: stop it and start another.
    case restart
}

public enum DesktopFrameStreamSessionGuard {
    public static func verdictAfterStart(lifecycleIsRunning: Bool, startedSession: Int, currentSession: Int) -> DesktopFrameStreamStartVerdict {
        guard lifecycleIsRunning else { return .stop }
        return startedSession == currentSession ? .keep : .restart
    }

    public static func endedStreamIsTheRunningOne(endedSession: Int, currentSession: Int, hasStream: Bool) -> Bool {
        hasStream && endedSession == currentSession
    }
}

/// When a change is a reason to stop waiting for the quiet window. A change that lies outside the pressed control,
/// in a region that was not already changing before the input, is the action's own result, not a press flash or
/// background noise; the caller still confirms it with a second frame before it believes it.
public enum DesktopEarlySettle {
    /// How long after the change the confirming frame is read.
    public static let confirmDelayMs: Double = 50
    /// How far back "already changing" looks before the input.
    public static let noisyWindowMs: Double = 1_500

    /// The quiet a step must show before the screen counts as done. When more steps follow it they baseline the
    /// screen this one left, so a two-phase transition or a stepped spinner (gaps of 50 to 100 ms) must not be
    /// taken for finished: the wait is doubled.
    public static func confirmDelayMs(hasMoreSteps: Bool) -> Double { hasMoreSteps ? 110 : confirmDelayMs }

    /// A session shorter than this has not seen enough of the screen to say where it was already changing.
    public static let minSessionAgeMs: Double = 500

    /// The running session must itself have watched this long before an early exit: noise that started while the
    /// stream was stopped is in neither the carried rectangles nor the new session's history.
    public static let minSessionObservedMs: Double = 150

    /// Whether the stream has watched the screen long enough to know where it was already changing. The time it
    /// was stopped (a review card open) is not watched time, and the running session must have watched a little
    /// itself.
    public static func historyCoversNoise(_ observed: DesktopStreamObserved?) -> Bool {
        guard let observed else { return false }
        return observed.totalMs >= minSessionAgeMs && observed.sessionMs >= minSessionObservedMs
    }

    /// How far the pressed control's frame is grown before the containment test, in display points: its focus ring
    /// and bezel repaint just outside the Accessibility frame. The caller scales it by the frame's pixels per point.
    public static let controlPaddingPx: Double = 8

    /// The part of this event's change that is a candidate, or `nil`: the event is from another session, says
    /// nowhere, lies only inside the pressed control, or touches a region that was already changing.
    /// Each clean part of this event's change, on its own: a confirming compare over their union could span noise
    /// between them. A rectangle is clean when it is not inside the pressed control (grown by `controlPadding`
    /// frame pixels: its focus ring and bezel) and touches nothing that was already changing. Empty: the event is
    /// from another session, says nowhere, or has no clean part.
    public static func candidateRects(
        event: DesktopFrameEvent,
        inputSession: Int,
        controlRect: DesktopRect?,
        noisyRects: [DesktopRect],
        controlPadding: Double = controlPaddingPx
    ) -> [DesktopRect] {
        guard event.mark.session == inputSession, !event.dirtyRects.isEmpty else { return [] }
        return event.dirtyRects.filter { rect in
            guard rect.width > 0, rect.height > 0 else { return false }
            if let controlRect, contains(padded(controlRect, by: controlPadding), rect) { return false }
            return !noisyRects.contains { DesktopDirtyRects.overlaps($0, rect) }
        }
    }

    /// The union of `candidateRects`, or `nil`: the event is not a candidate.
    public static func candidateRegion(
        event: DesktopFrameEvent,
        inputSession: Int,
        controlRect: DesktopRect?,
        noisyRects: [DesktopRect],
        controlPadding: Double = controlPaddingPx
    ) -> DesktopRect? {
        let clean = candidateRects(
            event: event, inputSession: inputSession, controlRect: controlRect, noisyRects: noisyRects, controlPadding: controlPadding
        )
        guard let first = clean.first else { return nil }
        return clean.dropFirst().reduce(first) { union($0, $1) }
    }

    private static func padded(_ rect: DesktopRect, by pad: Double) -> DesktopRect {
        DesktopRect(
            x: rect.x - pad, y: rect.y - pad,
            width: rect.width + 2 * pad, height: rect.height + 2 * pad
        )
    }

    private static func contains(_ outer: DesktopRect, _ inner: DesktopRect) -> Bool {
        inner.x >= outer.x && inner.y >= outer.y
            && inner.x + inner.width <= outer.x + outer.width && inner.y + inner.height <= outer.y + outer.height
    }

    public static func union(_ a: DesktopRect, _ b: DesktopRect) -> DesktopRect {
        let x0 = min(a.x, b.x), y0 = min(a.y, b.y)
        return DesktopRect(x: x0, y: y0, width: max(a.x + a.width, b.x + b.width) - x0, height: max(a.y + a.height, b.y + b.height) - y0)
    }
}

/// How long a stream has really watched the screen: all its sessions since the history began (`totalMs`, the time
/// it was stopped not counted) and the running one alone (`sessionMs`).
public struct DesktopStreamObserved: Equatable, Sendable {
    public var totalMs: Double
    public var sessionMs: Double
    public init(totalMs: Double, sessionMs: Double) {
        self.totalMs = totalMs
        self.sessionMs = sessionMs
    }
}
