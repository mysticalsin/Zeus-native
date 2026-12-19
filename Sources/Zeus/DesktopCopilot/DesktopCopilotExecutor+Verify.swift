import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    // MARK: - Settle and Post-Action Verification

    /// What waiting for the screen to settle saw: every frame change after the input (no pixels), and how it ended.
    struct SettleReport {
        var outcome: DesktopSettle.Outcome
        var events: [DesktopFrameEvent]
        /// The early exit saw the change persist in a second frame: nothing is left to compare.
        var confirmedChange = false
    }

    /// Waits for the screen after an input, driven by stream frame events on the host clock; never a fixed
    /// sleep. It starts counting at `startMs`, the moment the input went out (the change can land before this
    /// function is even called), and ends when the screen has been quiet for the profile's window. A change
    /// is never taken as the answer by itself: what changed, and whether it stayed changed, is the pixels' call.
    func settleAfterAction(
        profile: DesktopSettleProfile,
        since mark: DesktopFrameMark,
        startedAtMs startMs: Double,
        token: UInt64,
        earlyExit: EarlyExit? = nil
    ) async throws -> SettleReport {
        var settle = DesktopSettle(profile: profile, startMs: startMs)
        var cursor = mark
        var events: [DesktopFrameEvent] = []
        // A change outside the pressed control, in a region that was quiet before the input, waits for one more
        // frame `confirmDelayMs` after the LAST such change; if that frame still differs from the baseline in any of
        // the changed regions (each compared on its own), the action is done. Every new candidate re-arms the wait.
        var pendingConfirm: (atMs: Double, regions: [DesktopRect])?
        func absorb(_ event: DesktopFrameEvent) {
            cursor = event.mark
            guard event.atMs >= startMs else { return }
            events.append(event)
            settle.recordChange(atMs: event.atMs)
            if let earlyExit {
                let rects = DesktopEarlySettle.candidateRects(
                    event: event, inputSession: mark.session, controlRect: earlyExit.controlRect,
                    noisyRects: earlyExit.noisyRects, controlPadding: earlyExit.controlPadding
                )
                if !rects.isEmpty {
                    var regions = pendingConfirm?.regions ?? []
                    for rect in rects where !regions.contains(rect) { regions.append(rect) }
                    pendingConfirm = (event.atMs + earlyExit.confirmDelayMs, Array(regions.suffix(16)))
                }
            }
        }
        while true {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            let decision = settle.decision(nowMs: host.nowMs())
            if let earlyExit, let pending = pendingConfirm, decision != .settled(.timedOut) {
                if host.nowMs() < pending.atMs {
                    if let event = await host.nextFrameEvent(after: cursor, deadlineMs: pending.atMs) { absorb(event) }
                    continue
                }
                pendingConfirm = nil
                if await earlyExitConfirmed(earlyExit, regions: pending.regions, token: token) {
                    return SettleReport(outcome: .changedThenQuiet, events: events, confirmedChange: true)
                }
                guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                continue
            }
            switch decision {
            case .settled(let outcome):
                // Changes that landed while the input was still going out are already in the stream's history
                // and not yet in the settle state: take them before calling the screen settled.
                if outcome != .timedOut, let late = await host.nextFrameEvent(after: cursor, deadlineMs: host.nowMs()) {
                    absorb(late)
                    continue
                }
                return SettleReport(outcome: outcome, events: events)
            case .waitUntil(let wakeMs):
                if let event = await host.nextFrameEvent(after: cursor, deadlineMs: wakeMs) { absorb(event) }
            }
        }
    }

    /// What the early exit needs: the screen as it was at the input, the pressed control in frame pixels (`nil` for a
    /// key or a scroll) and where the screen was already changing before the input.
    struct EarlyExit {
        let baseline: FrameSnapshot
        let controlRect: DesktopRect?
        let noisyRects: [DesktopRect]
        /// The control padding in frame pixels (display points scaled by the frame's pixels per point).
        let controlPadding: Double
        /// How long after the last candidate change the screen must have stayed quiet outside the control.
        let confirmDelayMs: Double
    }

    /// One frame, read now: does it still differ from the baseline in any of the regions where a change was
    /// reported? Each region is compared on its own, so noise between two of them cannot count.
    private func earlyExitConfirmed(_ earlyExit: EarlyExit, regions: [DesktopRect], token: UInt64) async -> Bool {
        guard let current = await capturePrimaryFrame(actionPath: true, near: nil),
              token == epoch, !Task.isCancelled else { return false }
        for region in regions {
            let result = await Self.frameCompareOffMain(old: earlyExit.baseline, new: current, region: region)
            // The compare is a suspension: a run cancelled during it must not report anything.
            guard token == epoch, !Task.isCancelled else { return false }
            if result == .different { return true }
        }
        return false
    }

    /// The pressed control in frame pixels: its Accessibility frame, or the click patch for a raw click.
    static func pressedControlRect(step: DesktopActionStep, target: DesktopControlTarget?, frame: FrameSnapshot) -> DesktopRect? {
        if let control = target?.control, frame.displayBounds.width > 0, frame.displayBounds.height > 0 {
            let scaleX = Double(frame.width) / frame.displayBounds.width
            let scaleY = Double(frame.height) / frame.displayBounds.height
            return DesktopRect(
                x: (control.x - frame.displayBounds.x) * scaleX, y: (control.y - frame.displayBounds.y) * scaleY,
                width: control.width * scaleX, height: control.height * scaleY
            )
        }
        return clickPatchRect(for: step, pixelWidth: frame.width, pixelHeight: frame.height)
    }

    /// Settles, then decides whether the action changed the screen. With a stream, settling waits for quiet, and
    /// a screen that changed is compared with the baseline over the changed region once it is still: a press flash
    /// that went back, a caret or a video elsewhere do not make an action "done" on their own. The dirty
    /// rectangles only say where to compare (everywhere, when the stream did not say or restarted). Silence from
    /// a stream that stalled or died proves nothing: the pixels decide through one capture. Without a stream (a
    /// one-shot capture, a test seam) it reads one frame and compares it with the baseline.
    func verifyAfterStep(
        step: DesktopActionStep,
        localOnly: Bool,
        hasMore: Bool,
        token: UInt64,
        since mark: DesktopFrameMark,
        inputAtMs: Double,
        baselineAtInput: FrameSnapshot? = nil,
        pressedControl: DesktopControlTarget? = nil
    ) async throws -> String? {
        guard !localOnly, step.action.isMutating else {
            VoiceLatency.shared.mark(.settleDone)
            VoiceLatency.shared.mark(.verifyDone)
            return nil
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let baseline = (observationIsStale ? nil : cachedObservation?.frame) ?? baselineAtInput
        var profile = DesktopSettleProfile.profile(for: step.action)
        if DesktopCopilotSettings.shared.slowerMouseMovement { profile = profile.withMinimum(atLeast: 250) }

        var changed = false
        var verdictIsIn = false
        if host.frameStreamDeliversEvents {
            var earlyExit: EarlyExit?
            // A session that just started (a review closed and the stream came back) has no history of what was
            // already changing, so a change after the input cannot be told from noise: wait the full quiet window.
            if let baseline,
               DesktopEarlySettle.historyCoversNoise(host.frameObservedMs(atMs: inputAtMs)) {
                earlyExit = EarlyExit(
                    baseline: baseline,
                    controlRect: Self.pressedControlRect(step: step, target: pressedControl, frame: baseline),
                    noisyRects: host.recentChangeRegions(beforeMs: inputAtMs, withinMs: DesktopEarlySettle.noisyWindowMs),
                    controlPadding: DesktopEarlySettle.controlPaddingPx * Double(baseline.width) / max(1, baseline.displayBounds.width),
                    confirmDelayMs: DesktopEarlySettle.confirmDelayMs(hasMoreSteps: hasMore)
                )
            }
            let report = try await settleAfterAction(profile: profile, since: mark, startedAtMs: inputAtMs, token: token, earlyExit: earlyExit)
            VoiceLatency.shared.mark(.settleDone)
            if report.outcome == .noChange, !host.frameStreamDeliversEvents {
                // Silence from a stream that has since stalled or died proves nothing: the pixels decide below.
            } else {
                changed = report.confirmedChange ? true : try await screenChanged(after: report, baseline: baseline, step: step, since: mark, token: token)
                verdictIsIn = true
            }
            if verdictIsIn {
                // The observed frame now shows the screen as it was. Keep its bounds, but the next step that needs a
                // baseline reads a fresh frame instead of comparing against this one.
                if let observed = cachedObservation {
                    cachedObservation = (observed.frame, nil)
                    observationIsStale = true
                }
                freshFrameCache = nil
            }
        }
        if !verdictIsIn {
            guard let baseline else {
                VoiceLatency.shared.mark(.settleDone)
                VoiceLatency.shared.mark(.verifyDone)
                return nil
            }
            // No stream to wait on. Only a real one-shot capture needs the pause for the screen to catch up.
            if frameCaptureOverride == nil { await host.sleep(milliseconds: Int(profile.minMs)) }
            VoiceLatency.shared.mark(.settleDone)
            guard let nextFrame = await capturePrimaryFrame(actionPath: true, near: Self.targetPoint(for: step, bounds: baseline.displayBounds)) else {
                throw DesktopExecutorError.unsupported("No current screen. Paused.")
            }
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            let verdict = await Self.frameCompareOffMain(old: baseline, new: nextFrame, region: nil)
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            changed = verdict == .different
            freshFrameCache = nextFrame
            cachedObservation = (nextFrame, nil)
            observationIsStale = false
        }
        let feedback = recordGuardAfter(step: step, screenChanged: changed, hasMoreSteps: hasMore)
        VoiceLatency.shared.mark(.verifyDone)
        return feedback
    }

    /// After a settle that saw a change: compare the baseline with the settled screen over the changed region.
    private func screenChanged(
        after report: SettleReport,
        baseline: FrameSnapshot?,
        step: DesktopActionStep,
        since mark: DesktopFrameMark,
        token: UInt64
    ) async throws -> Bool {
        guard report.outcome.sawChange else { return false }
        // Nothing to compare with: the stream's report stands.
        guard let baseline,
              let current = await capturePrimaryFrame(actionPath: true, near: Self.targetPoint(for: step, bounds: baseline.displayBounds)) else {
            return DesktopChangeVerdict.screenChanged(sawChange: true, compare: nil)
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let region = DesktopChangeVerdict.compareRegion(events: report.events, inputSession: mark.session)
        let compare = await Self.frameCompareOffMain(old: baseline, new: current, region: region)
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        return DesktopChangeVerdict.screenChanged(sawChange: true, compare: compare)
    }

    // MARK: - Click-Time Recheck (G5)

    /// Just before an input: the target must still look and belong the way it did when it was observed. It always
    /// reads a frame and compares the pixel patch around the target with the observed frame; dirty rectangles
    /// are only a hint for settling and prove nothing here. It also compares the app that owns the target (the
    /// topmost non-Zeus window under it) and the focused element with their step-start values. A mismatch
    /// refuses the step and drops the stale observation, so the agent looks again instead of acting blind.
    ///
    /// `streamAvailable` is what `ensureFrameStreamAfterReview` reported: when the stream could not come back,
    /// the frame comes straight from a one-shot capture instead of waiting on a stream that is not there.
    func recheckTarget(
        step: DesktopActionStep,
        baseline: FrameSnapshot,
        observed: DesktopTargetIdentity,
        streamAvailable: Bool,
        token: UInt64
    ) async throws {
        guard let current = await capturePrimaryFrame(actionPath: true, useStream: streamAvailable, near: Self.targetPoint(for: step, bounds: baseline.displayBounds)) else {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            throw refuseTarget()
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let patch = Self.patchCompare(old: baseline, current: current, step: step)
        let currentIdentity = targetIdentity(for: step, bounds: baseline.displayBounds)
        if case .refuse = DesktopClickRecheck.evaluate(observed: observed, current: currentIdentity, patch: patch) {
            throw refuseTarget()
        }
    }

    /// Drops the observation the refused step was based on, so the next look starts fresh.
    private func refuseTarget() -> DesktopExecutorError {
        cachedObservation = nil
        freshFrameCache = nil
        return .targetChanged
    }

    /// The screen once the pointer has arrived at the target: the baseline of the recheck right before the click.
    /// A hover highlight the pointer caused is then part of the baseline instead of a false "target changed".
    /// The change window this leaves open (the pointer's arrival to this read, one fixed wait) is covered by the
    /// app and focus identity compared at the recheck, and by the approval-time compare before the move.
    func baselineAfterPointerMove(
        step: DesktopActionStep,
        before: FrameSnapshot,
        streamAvailable: Bool,
        movedAt stamp: (mark: DesktopFrameMark, atMs: Double),
        token: UInt64
    ) async throws -> FrameSnapshot {
        if streamAvailable, host.frameStreamDeliversEvents {
            try await waitForClickPatchToGoQuiet(step: step, frame: before, movedAt: stamp, token: token)
        }
        let moved = await capturePrimaryFrame(actionPath: true, useStream: streamAvailable, near: Self.targetPoint(for: step, bounds: before.displayBounds))
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        guard let moved else { throw refuseTarget() }
        return moved
    }

    /// A hover highlight can fade in over many frames, so the baseline read right after the pointer arrives may
    /// catch it half-way and the recheck would then see the rest as a changed target. Waits, driven by frame
    /// changes, until the click patch has been still for `hoverQuietMs`, at most `hoverCapMs` after the move. An
    /// app with no hover feedback never fires an event, so this returns at once for it.
    func waitForClickPatchToGoQuiet(
        step: DesktopActionStep,
        frame: FrameSnapshot,
        movedAt stamp: (mark: DesktopFrameMark, atMs: Double),
        token: UInt64
    ) async throws {
        let patch = Self.clickPatchRect(for: step, pixelWidth: frame.width, pixelHeight: frame.height)
        var cursor = stamp.mark
        var lastChangeMs: Double?
        while true {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            let capMs = stamp.atMs + Self.hoverCapMs
            let deadlineMs = min(capMs, (lastChangeMs ?? host.nowMs()) + Self.hoverQuietMs)
            if host.nowMs() >= deadlineMs { return }
            guard let event = await host.nextFrameEvent(after: cursor, deadlineMs: deadlineMs) else { return }
            cursor = event.mark
            guard event.atMs >= stamp.atMs else { continue }
            let touchesPatch = patch.map { event.dirtyRects.isEmpty || DesktopDirtyRects.intersects(event.dirtyRects, $0) } ?? true
            if touchesPatch { lastChangeMs = event.atMs }
        }
    }

    static let hoverQuietMs: Double = 40
    static let hoverCapMs: Double = 120

    /// Where the step aims, in Quartz space, or `nil` for a step with no point.
    static func targetPoint(for step: DesktopActionStep, bounds: DesktopRect) -> DesktopPoint? {
        guard step.action.isClick || step.action == .move || step.action == .scroll, let nx = step.x, let ny = step.y else { return nil }
        return DesktopCoordinateSpace.screenPoint(normalizedX: nx, normalizedY: ny, in: bounds)
    }

    /// The click patch in frame pixels, or `nil` for a step with no click target.
    static func clickPatchRect(for step: DesktopActionStep, pixelWidth: Int, pixelHeight: Int) -> DesktopRect? {
        guard step.action.isClick, let nx = step.x, let ny = step.y else { return nil }
        let patch = DesktopPatchCompare.clickPatchRect(normalizedX: nx, normalizedY: ny, imageWidth: pixelWidth, imageHeight: pixelHeight)
        return DesktopRect(x: Double(patch.x), y: Double(patch.y), width: Double(patch.width), height: Double(patch.height))
    }

    /// The part of the observed frame that must be unchanged: the click patch, or the whole frame for a keyboard step.
    static func patchRegion(for step: DesktopActionStep, in frame: FrameSnapshot) -> DesktopRect {
        clickPatchRect(for: step, pixelWidth: frame.width, pixelHeight: frame.height)
            ?? DesktopRect(x: 0, y: 0, width: Double(frame.width), height: Double(frame.height))
    }

    // MARK: - Frame Comparison (full resolution)

    /// Compares the click patch (or, for a keyboard step, the whole frame) at the frame's own resolution. The
    /// old non-click compare shrank the frame to 480 px wide first and was about nine times less sensitive (S8).
    static func patchCompare(old: FrameSnapshot, current: FrameSnapshot, step: DesktopActionStep) -> DesktopFrameCompare.Result {
        let region = step.action.isClick && step.x != nil && step.y != nil
            ? patchRegion(for: step, in: old)
            : nil
        return frameCompare(old: old, new: current, region: region)
    }

    static func patchMatches(old: FrameSnapshot, current: FrameSnapshot, step: DesktopActionStep) -> Bool {
        patchCompare(old: old, current: current, step: step).isSameEnough
    }

    /// Region hash first, then a full-resolution compare. `region` is in frame pixels, `nil` for the whole frame.
    nonisolated static func frameCompare(old: FrameSnapshot, new: FrameSnapshot, region: DesktopRect?) -> DesktopFrameCompare.Result {
        if old.cgImage === new.cgImage { return .identical }
        if old.mark != .none, old.mark == new.mark { return .identical }
        guard old.width == new.width, old.height == new.height else { return .different }
        let crop = region.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        guard let oldPlane = pixelPlane(of: old.cgImage, crop: crop),
              let newPlane = pixelPlane(of: new.cgImage, crop: crop) else { return .different }
        return DesktopFrameCompare.compare(old: oldPlane, new: newPlane)
    }

    #if DEBUG
    /// Test seam: runs after a whole-frame compare finished and before its caller resumes. A test cancels the
    /// run here, which is the suspension where a caller can lose its epoch.
    nonisolated(unsafe) static var testingAfterCompare: (@Sendable () async -> Void)?
    /// Test seam: where the whole-frame compares ran, so a test can see none of them held the main actor.
    nonisolated(unsafe) static var testingCompareThreads: (onMain: Int, offMain: Int) = (0, 0)
    #endif

    /// `frameCompare` for a whole frame: two full-resolution frames are copied and walked, which must not hold the
    /// main actor while the run waits on it.
    static func frameCompareOffMain(old: FrameSnapshot, new: FrameSnapshot, region: DesktopRect?) async -> DesktopFrameCompare.Result {
        let result = await Task.detached(priority: .userInitiated) {
            let result = frameCompare(old: old, new: new, region: region)
            noteCompareThread()
            return result
        }.value
        #if DEBUG
        await testingAfterCompare?()
        #endif
        return result
    }

    /// Sync on purpose: `Thread.isMainThread` cannot be read from an async context.
    nonisolated static func noteCompareThread() {
        #if DEBUG
        if Thread.isMainThread { testingCompareThreads.onMain += 1 } else { testingCompareThreads.offMain += 1 }
        #endif
    }

    nonisolated static func pixelPlane(of image: CGImage, crop: CGRect?) -> DesktopPixelPlane? {
        let target: CGImage
        if let crop {
            guard let cropped = image.cropping(to: crop) else { return nil }
            target = cropped
        } else {
            target = image
        }
        guard let bytes = rgbaBytes(of: target, width: target.width, height: target.height) else { return nil }
        return DesktopPixelPlane(width: target.width, height: target.height, rgba: bytes)
    }

    nonisolated static func rgbaBytes(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ok = bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }
}
