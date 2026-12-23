import AppKit
import Foundation
import Observation
import ZeusCore

/// Everything the Zeus Live cursor layer draws, as data. Positions are global AppKit points. The layer samples the
/// glide itself from the clock, so no per-frame model writes are needed: the driver only sets a plan and the layer
/// does the rest.
@MainActor @Observable
final class LiveCursorVisuals {
    var isActive = false
    /// Frozen after a takeover: an outline cursor that does not move.
    var isHollow = false
    /// Real pointer input is being posted: the screen edge shows the two-tone HID rim.
    var hidTier = false
    var opacity = 1.0
    /// While true the layer keeps a 60 fps timeline; otherwise it is still and costs nothing.
    var isAnimating = false

    var glide = LiveGlide.plan(from: .zero, to: .zero, speed: .standard, reduceMotion: true)
    var glideStartMs = 0.0
    var plan: LiveCursorPlan?
    /// A jump between displays that do not touch: fade out, move, fade in.
    var isDisplayJump = false

    static func nowMs() -> Double { ProcessInfo.processInfo.systemUptime * 1_000 }

    /// Where the cursor is at `timeMs`.
    func position(atMs timeMs: Double) -> CGPoint {
        let elapsed = timeMs - glideStartMs
        if isDisplayJump { return elapsed < 80 ? glide.from : glide.to }
        return glide.sample(atMs: elapsed).point
    }

    func velocity(atMs timeMs: Double) -> CGPoint { glide.sample(atMs: timeMs - glideStartMs).velocity }

    func isGliding(atMs timeMs: Double) -> Bool {
        !glide.isReduced && !isDisplayJump && timeMs - glideStartMs < Double(glide.durationMs)
    }
}

/// Turns executor cues into cursor visuals. One per Live session host; the Buddy overlay draws what it sets.
@MainActor
final class LiveCursorDriver: LiveCursorSink, LiveCursorControl {
    let visuals: LiveCursorVisuals
    /// Tells the overlay owner to show or hide its windows for Live, whatever the buddy preference says.
    var onActiveChanged: (@MainActor (Bool) -> Void)?
    private var settle: Task<Void, Never>?

    init(visuals: LiveCursorVisuals) { self.visuals = visuals }

    private func displayFrames() -> [CGRect] { NSScreen.screens.map(\.frame) }

    func fadeIn() {
        if !visuals.isActive {
            let start = NSEvent.mouseLocation
            visuals.glide = LiveGlide.plan(from: start, to: start, speed: .standard, reduceMotion: true)
            visuals.glideStartMs = LiveCursorVisuals.nowMs()
            visuals.plan = nil
        }
        visuals.isHollow = false
        visuals.isActive = true
        visuals.opacity = 1
        onActiveChanged?(true)
    }

    func fadeOut() {
        visuals.opacity = 0
        visuals.hidTier = false
        settle?.cancel()
        settle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, self.visuals.opacity == 0 else { return }
            self.visuals.isActive = false
            self.visuals.isAnimating = false
            self.onActiveChanged?(false)
        }
    }

    func freezeHollow() {
        let now = LiveCursorVisuals.nowMs()
        let here = visuals.position(atMs: now)
        visuals.glide = LiveGlide.plan(from: here, to: here, speed: .standard, reduceMotion: true)
        visuals.glideStartMs = now
        visuals.plan = nil
        visuals.isHollow = true
        visuals.hidTier = false
        visuals.isAnimating = false
    }

    func setHIDTierActive(_ active: Bool) { visuals.hidTier = active }

    func perform(_ cue: LiveCursorCue, speed: LiveCursorSpeed, reduceMotion: Bool) -> LiveCursorPlan {
        let now = LiveCursorVisuals.nowMs()
        visuals.isHollow = false
        let here = visuals.position(atMs: now)
        var plan = LiveCursorPlanner.plan(cue: cue, from: here, speed: speed, reduceMotion: reduceMotion)
        visuals.isDisplayJump = false

        if visuals.isGliding(atMs: now), !reduceMotion {
            // Cut mid-glide: the new curve leaves at the velocity the old one had, so nothing jumps or stalls.
            plan.glide = visuals.glide.retargeted(atMs: now - visuals.glideStartMs, to: plan.glide.to, speed: speed)
        } else if !reduceMotion {
            let crossing = LiveDisplayCrossing.plan(from: here, to: plan.glide.to, displays: displayFrames())
            if case .fadeBetween(let outMs, let inMs) = crossing {
                plan.glide = LiveGlide(from: here, control: here, to: plan.glide.to, durationMs: outMs + inMs, bulge: 0,
                                       streakMs: 0, crossFadeMs: 0, staticRingMs: 0, isReduced: false)
                visuals.isDisplayJump = true
            }
        }
        visuals.glide = plan.glide
        visuals.glideStartMs = now
        visuals.plan = plan
        visuals.isActive = true
        visuals.opacity = 1
        visuals.isAnimating = true
        let tail = Double(plan.glide.durationMs + max(plan.glide.crossFadeMs, plan.glide.staticRingMs)) + 700
        settle?.cancel()
        settle = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(tail)))
            guard !Task.isCancelled else { return }
            self?.visuals.isAnimating = false
        }
        return plan
    }
}
