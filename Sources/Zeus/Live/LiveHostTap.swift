import CoreGraphics
import Foundation
import ZeusCore

/// A `DesktopHost` that sits between the executor and the real host. It turns every posted event and every
/// Accessibility press into a cursor cue, so the Zeus cursor follows today's executor with no change to it, and it
/// carries the kill flag: once `kill()` is called nothing more is posted or pressed, and a post throws `cancelled`.
///
/// In Watch the cursor makes the action wait (glide plus a 150 ms dwell) on the async calls: `accessibilityPress`
/// and `sleep`. `post` is synchronous on the executor's path, so a posted event shows its cue and goes out at once.
@MainActor
final class LiveHostTap: DesktopHostDecorating {
    private var inner: any DesktopHost
    private let cursor: any LiveCursorSink
    private let speed: @MainActor () -> LiveCursorSpeed
    private let reduceMotion: @MainActor () -> Bool
    private let screenHeight: @MainActor () -> Double
    private let caretRect: @MainActor () -> CGRect?
    private(set) var isKilled = false

    init(inner: any DesktopHost, cursor: any LiveCursorSink, speed: @escaping @MainActor () -> LiveCursorSpeed,
         reduceMotion: @escaping @MainActor () -> Bool, screenHeight: @escaping @MainActor () -> Double,
         caretRect: @escaping @MainActor () -> CGRect?) {
        self.inner = inner
        self.cursor = cursor
        self.speed = speed
        self.reduceMotion = reduceMotion
        self.screenHeight = screenHeight
        self.caretRect = caretRect
    }

    var wrappedHost: any DesktopHost {
        get { inner }
        set { inner = newValue }
    }

    /// Nothing is posted after this. The edge rim goes dark with it.
    func kill() {
        isKilled = true
        cursor.setHIDTierActive(false)
    }

    func revive() { isKilled = false }

    /// Quartz (y down from the top of the primary display) to AppKit (y up from the bottom).
    private func appKit(_ point: DesktopPoint) -> CGPoint {
        CGPoint(x: point.x, y: screenHeight() - point.y)
    }

    // MARK: Input

    func post(_ event: DesktopInputEvent) throws {
        // A killed tap refuses loudly. Dropping the event silently would let the executor go on believing it posted.
        guard !isKilled else { throw DesktopExecutorError.cancelled }
        switch event {
        case .mouseMove(let point):
            _ = cursor.perform(.glide(to: appKit(point)), speed: speed(), reduceMotion: reduceMotion())
        case .click(let point, let rightButton, let clickCount):
            let kind: LiveClickKind = rightButton ? .right : (clickCount >= 2 ? .double : .single)
            _ = cursor.perform(.click(at: appKit(point), kind: kind), speed: speed(), reduceMotion: reduceMotion())
        case .scroll(let dy):
            _ = cursor.perform(.scroll(dy: dy), speed: speed(), reduceMotion: reduceMotion())
        case .unicodeText:
            let secure = inner.focusedElementIsSecure()
            _ = cursor.perform(.typing(caret: secure ? nil : caretRect(), secure: secure), speed: speed(),
                               reduceMotion: reduceMotion())
        case .chord:
            break
        }
        // Real input is going out: the HID tier. An AXPress never reaches here.
        cursor.setHIDTierActive(true)
        try inner.post(event)
    }

    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        guard !isKilled else { return false }
        let control = target.control
        let center = appKit(DesktopPoint(x: control.x + control.width / 2, y: control.y + control.height / 2))
        let plan = cursor.perform(.glide(to: center), speed: speed(), reduceMotion: reduceMotion())
        let wait = speed().actionDelayMs(glideMs: plan.glide.durationMs, reduceMotion: reduceMotion())
        if wait > 0 {
            await inner.sleep(milliseconds: wait)
            guard !isKilled else { return false }
        }
        let pressed = await inner.accessibilityPress(target)
        if pressed {
            _ = cursor.perform(.click(at: center, kind: .single), speed: speed(), reduceMotion: reduceMotion())
        }
        return pressed
    }

    // MARK: Pacing seam for HID steps

    /// Registers this tap with `LiveStepPacing` so a HID poster can wait for the glide before it posts.
    func installPacing() {
        let pacing = LiveStepPacing.shared
        pacing.glideAndDelay = { [weak self] point in
            guard let self else { return 0 }
            let plan = self.cursor.perform(.glide(to: point), speed: self.speed(), reduceMotion: self.reduceMotion())
            return self.speed().actionDelayMs(glideMs: plan.glide.durationMs, reduceMotion: self.reduceMotion())
        }
        pacing.sleep = { [weak self] milliseconds in await self?.inner.sleep(milliseconds: milliseconds) }
        pacing.isRunAllowed = { [weak self] in !(self?.isKilled ?? true) }
    }

    func removePacing() {
        let pacing = LiveStepPacing.shared
        pacing.glideAndDelay = nil
        pacing.sleep = nil
        pacing.isRunAllowed = nil
    }

    // MARK: Pass-through

    func captureDisplayFrame() async -> DesktopRawCapture? { await inner.captureDisplayFrame() }
    func accessibilitySnapshot() async -> DesktopControlSnapshot? { await inner.accessibilitySnapshot() }
    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool {
        await inner.accessibilityStillMatches(target)
    }
    func focusedElementIsSecure() -> Bool { inner.focusedElementIsSecure() }
    func pointerLocation() -> DesktopPoint { inner.pointerLocation() }
    func secondsSinceLastKeyDown() -> TimeInterval { inner.secondsSinceLastKeyDown() }
    func nowMs() -> Double { inner.nowMs() }
    func sleep(milliseconds: Int) async { await inner.sleep(milliseconds: milliseconds) }
    func modelProviderOverride() -> BrainProvider? { inner.modelProviderOverride() }
    // The world-model members R2 added to DesktopHost: without these the protocol's no-op defaults would swallow them.
    func noteSyntheticInput() { inner.noteSyntheticInput() }
    func accessibilityInvalidate() { inner.accessibilityInvalidate() }
    func accessibilityCancelInFlight() { inner.accessibilityCancelInFlight() }
}
