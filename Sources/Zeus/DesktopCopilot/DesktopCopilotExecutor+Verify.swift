import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    // MARK: - Settle and Post-Action Verification

    /// What waiting for the screen to settle saw: every frame change on the way (no pixels), and how it ended.
    struct SettleReport {
        /// `nil` when the wait stopped early on a decisive change.
        var outcome: DesktopSettle.Outcome?
        var events: [DesktopFrameEvent]
        /// A change touched the click patch or covered a broad share of the frame: the action visibly worked.
        var decisive: Bool
        /// Where the wait stands, so the rest of the quiet window can be served later.
        var pending: PendingSettle
    }

    /// The quiet window of an action whose verdict was already in. It is served before the next frame read or
    /// the next input, never before the verdict.
    struct PendingSettle {
        var settle: DesktopSettle
        var cursor: DesktopFrameMark
    }

    /// Waits for the screen after an input, driven by stream frame events on the host clock; never a fixed
    /// sleep. It starts counting at `startMs`, the moment the input went out (the change can land before this
    /// function is even called), and stops at once on the first decisive change.
    func settleAfterAction(
        profile: DesktopSettleProfile,
        since mark: DesktopFrameMark,
        startedAtMs startMs: Double,
        step: DesktopActionStep,
        token: UInt64
    ) async throws -> SettleReport {
        var settle = DesktopSettle(profile: profile, startMs: startMs)
        var cursor = mark
        var events: [DesktopFrameEvent] = []
        /// Takes one change into the settle state. `true` when it is decisive.
        func absorb(_ event: DesktopFrameEvent) -> Bool {
            cursor = event.mark
            events.append(event)
            settle.recordChange(atMs: event.atMs)
            let patch = Self.clickPatchRect(for: step, pixelWidth: event.pixelWidth, pixelHeight: event.pixelHeight)
            return event.atMs >= startMs
                && DesktopDirtyRects.isDecisive(event.dirtyRects, pixelWidth: event.pixelWidth, pixelHeight: event.pixelHeight, patch: patch)
        }
        while true {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            switch settle.decision(nowMs: host.nowMs()) {
            case .settled(let outcome):
                // Changes that landed while the input was still going out are already in the stream's history
                // and not yet in the settle state: take them before calling the screen settled.
                if outcome != .timedOut, let late = await host.nextFrameEvent(after: cursor, deadlineMs: host.nowMs()) {
                    if absorb(late) {
                        return SettleReport(outcome: nil, events: events, decisive: true, pending: PendingSettle(settle: settle, cursor: cursor))
                    }
                    continue
                }
                return SettleReport(outcome: outcome, events: events, decisive: false, pending: PendingSettle(settle: settle, cursor: cursor))
            case .waitUntil(let wakeMs):
                if let event = await host.nextFrameEvent(after: cursor, deadlineMs: wakeMs), absorb(event) {
                    return SettleReport(outcome: nil, events: events, decisive: true, pending: PendingSettle(settle: settle, cursor: cursor))
                }
            }
        }
    }

    /// Serves what is left of the previous action's quiet window. Returns early when the run is cancelled.
    func finishPendingSettle(token: UInt64) async {
        guard var pending = pendingSettle else { return }
        pendingSettle = nil
        while token == epoch, !Task.isCancelled {
            switch pending.settle.decision(nowMs: host.nowMs()) {
            case .settled(let outcome):
                if outcome != .timedOut, let late = await host.nextFrameEvent(after: pending.cursor, deadlineMs: host.nowMs()) {
                    pending.cursor = late.mark
                    pending.settle.recordChange(atMs: late.atMs)
                    continue
                }
                return
            case .waitUntil(let wakeMs):
                if let event = await host.nextFrameEvent(after: pending.cursor, deadlineMs: wakeMs) {
                    pending.cursor = event.mark
                    pending.settle.recordChange(atMs: event.atMs)
                }
            }
        }
    }

    /// Settles, then decides whether the action changed the screen. With a stream the verdict comes from frame
    /// metadata: the first decisive change (one that touches the click patch or covers a broad share of the
    /// frame) ends it at once, leaving the quiet window for the next read or input. A small change waits for
    /// quiet, and the pixels are read only when it was too small to trust (a caret, a clock): region hash first,
    /// then a full-resolution compare over the changed region. Without a stream (a one-shot capture, a test
    /// seam) it reads one frame and compares it with the baseline.
    func verifyAfterStep(
        step: DesktopActionStep,
        localOnly: Bool,
        hasMore: Bool,
        token: UInt64,
        since mark: DesktopFrameMark,
        inputAtMs: Double
    ) async throws -> String? {
        guard !localOnly, step.action.isMutating else {
            VoiceLatency.shared.mark(.settleDone)
            VoiceLatency.shared.mark(.verifyDone)
            return nil
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let baseline = observationIsStale ? nil : cachedObservation?.frame
        var profile = DesktopSettleProfile.profile(for: step.action)
        if DesktopCopilotSettings.shared.slowerMouseMovement { profile = profile.withMinimum(atLeast: 250) }

        var changed = false
        var verdictIsIn = false
        if host.frameStreamDeliversEvents {
            let report = try await settleAfterAction(profile: profile, since: mark, startedAtMs: inputAtMs, step: step, token: token)
            VoiceLatency.shared.mark(.settleDone)
            if report.decisive {
                changed = true
                verdictIsIn = true
                pendingSettle = report.pending
            } else if report.outcome == .noChange, !host.frameStreamDeliversEvents {
                // Silence from a stream that has since died proves nothing: the pixels decide below.
            } else {
                changed = try await screenChanged(after: report, baseline: baseline, token: token)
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
            guard let nextFrame = await capturePrimaryFrame(actionPath: true) else {
                throw DesktopExecutorError.unsupported("No current screen. Paused.")
            }
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            changed = Self.frameCompare(old: baseline, new: nextFrame, region: nil) == .different
            freshFrameCache = nextFrame
            cachedObservation = (nextFrame, nil)
            observationIsStale = false
        }
        let feedback = recordGuardAfter(step: step, screenChanged: changed, hasMoreSteps: hasMore)
        VoiceLatency.shared.mark(.verifyDone)
        return feedback
    }

    private func screenChanged(after report: SettleReport, baseline: FrameSnapshot?, token: UInt64) async throws -> Bool {
        guard report.outcome?.sawChange == true, let last = report.events.last else { return false }
        let dirtyRects = report.events.flatMap(\.dirtyRects)
        let covered = DesktopDirtyRects.coveredFraction(dirtyRects, pixelWidth: last.pixelWidth, pixelHeight: last.pixelHeight)
        if covered >= DesktopDirtyRects.decisiveFraction { return true }
        // A change this small may be a blinking caret or a repaint of the same pixels. Let the pixels decide.
        guard let baseline,
              let region = DesktopDirtyRects.bounds(dirtyRects, pixelWidth: last.pixelWidth, pixelHeight: last.pixelHeight),
              let current = await capturePrimaryFrame(actionPath: true) else { return true }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        return Self.frameCompare(old: baseline, new: current, region: region) == .different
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
        guard let current = await capturePrimaryFrame(actionPath: true, useStream: streamAvailable) else {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            throw refuseTarget()
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        let patch = DesktopClickRecheck.Patch.compared(Self.patchCompare(old: baseline, current: current, step: step))
        let currentIdentity = targetIdentity(for: step, bounds: baseline.displayBounds)
        if case .refuse = DesktopClickRecheck.evaluate(observed: observed, current: currentIdentity, patch: patch) {
            throw refuseTarget()
        }
    }

    /// Drops the observation the refused step was based on, so the next look starts fresh.
    private func refuseTarget() -> DesktopExecutorError {
        cachedObservation = nil
        freshFrameCache = nil
        pendingSettle = nil
        return .targetChanged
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
    static func frameCompare(old: FrameSnapshot, new: FrameSnapshot, region: DesktopRect?) -> DesktopFrameCompare.Result {
        if old.cgImage === new.cgImage { return .identical }
        if old.mark != .none, old.mark == new.mark { return .identical }
        guard old.width == new.width, old.height == new.height else { return .different }
        let crop = region.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        guard let oldPlane = pixelPlane(of: old.cgImage, crop: crop),
              let newPlane = pixelPlane(of: new.cgImage, crop: crop) else { return .different }
        return DesktopFrameCompare.compare(old: oldPlane, new: newPlane)
    }

    static func pixelPlane(of image: CGImage, crop: CGRect?) -> DesktopPixelPlane? {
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

    static func rgbaBytes(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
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
