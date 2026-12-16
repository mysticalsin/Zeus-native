import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    // MARK: - Settle and Post-Action Verification

    /// What waiting for the screen to settle saw: how it ended, and every frame change on the way (no pixels).
    struct SettleReport {
        var outcome: DesktopSettle.Outcome
        var events: [DesktopFrameEvent]
    }

    /// Waits until the screen is quiet after an input, driven by stream frame events on the host clock. It never
    /// sleeps for a fixed time: it wakes on the next change or at the profile's next decision time.
    func settleAfterAction(profile: DesktopSettleProfile, since mark: DesktopFrameMark, token: UInt64) async throws -> SettleReport {
        var settle = DesktopSettle(profile: profile, startMs: host.nowMs())
        var cursor = mark
        var events: [DesktopFrameEvent] = []
        while true {
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            switch settle.decision(nowMs: host.nowMs()) {
            case .settled(let outcome):
                return SettleReport(outcome: outcome, events: events)
            case .waitUntil(let wakeMs):
                if let event = await host.nextFrameEvent(after: cursor, deadlineMs: wakeMs) {
                    cursor = event.mark
                    events.append(event)
                    settle.recordChange(atMs: event.atMs)
                }
            }
        }
    }

    /// Settles, then decides whether the action changed the screen. With a stream the answer comes from frame
    /// metadata, and the pixels are read only when the change was too small to trust (a caret, a clock): region
    /// hash first, then a full-resolution compare over the changed region. Without a stream (a one-shot capture,
    /// a test seam) it reads one frame and compares it with the baseline.
    func verifyAfterStep(
        step: DesktopActionStep,
        localOnly: Bool,
        hasMore: Bool,
        token: UInt64,
        since mark: DesktopFrameMark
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

        let changed: Bool
        if host.frameStreamDeliversEvents {
            let report = try await settleAfterAction(profile: profile, since: mark, token: token)
            VoiceLatency.shared.mark(.settleDone)
            changed = try await screenChanged(after: report, baseline: baseline, token: token)
            // The observed frame now shows the screen as it was. Keep its bounds, but the next step that needs a
            // baseline reads a fresh frame instead of comparing against this one.
            if let observed = cachedObservation {
                cachedObservation = (observed.frame, nil)
                observationIsStale = true
            }
            freshFrameCache = nil
        } else {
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
        let feedback = guardState.recordAfter(step: step, screenChanged: changed, hasMoreSteps: hasMore)
        VoiceLatency.shared.mark(.verifyDone)
        return feedback
    }

    private func screenChanged(after report: SettleReport, baseline: FrameSnapshot?, token: UInt64) async throws -> Bool {
        guard report.outcome.sawChange, let last = report.events.last else { return false }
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

    /// Just before an input: the target must still look and belong the way it did when it was observed. Compares
    /// the pixel patch around it with the observed frame, the frontmost app and the focused element. A mismatch
    /// refuses the step and drops the stale observation, so the agent looks again instead of acting blind.
    ///
    /// `reference` is a frame already read and compared earlier in this step. While the stream has run without a
    /// gap since it, and no dirty rectangle touches the patch, the patch is provably unchanged and no frame is
    /// read at all. Returns the frame it read, if it read one.
    @discardableResult
    func recheckTarget(
        step: DesktopActionStep,
        baseline: FrameSnapshot,
        reference: FrameSnapshot?,
        token: UInt64
    ) async throws -> FrameSnapshot? {
        let patchRegion = Self.patchRegion(for: step, in: baseline)
        let referenceMark = reference?.mark ?? baseline.mark
        let needsPixelCompare = host.frameChanges(since: referenceMark).map {
            DesktopClickRecheck.needsPixelCompare(since: referenceMark, changes: $0, patch: patchRegion)
        } ?? true

        var frameRead: FrameSnapshot?
        let patch: DesktopClickRecheck.Patch
        if needsPixelCompare {
            guard let current = await capturePrimaryFrame(actionPath: true) else {
                guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
                throw refuseTarget()
            }
            guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
            frameRead = current
            patch = .compared(Self.patchCompare(old: baseline, current: current, step: step))
        } else {
            patch = .unchanged
        }
        let currentIdentity = DesktopTargetIdentity(
            frontmostProcessID: host.frontmostProcessID(),
            focusedElementIdentity: host.focusedElementIdentity()
        )
        if case .refuse = DesktopClickRecheck.evaluate(observed: baseline.identity, current: currentIdentity, patch: patch) {
            throw refuseTarget()
        }
        return frameRead
    }

    /// Drops the observation the refused step was based on, so the next look starts fresh.
    private func refuseTarget() -> DesktopExecutorError {
        cachedObservation = nil
        freshFrameCache = nil
        return .targetChanged
    }

    /// The part of the observed frame that must be unchanged: the click patch, or the whole frame for a keyboard step.
    static func patchRegion(for step: DesktopActionStep, in frame: FrameSnapshot) -> DesktopRect {
        guard step.action.isClick, let nx = step.x, let ny = step.y else {
            return DesktopRect(x: 0, y: 0, width: Double(frame.width), height: Double(frame.height))
        }
        let patch = DesktopPatchCompare.clickPatchRect(normalizedX: nx, normalizedY: ny, imageWidth: frame.width, imageHeight: frame.height)
        return DesktopRect(x: Double(patch.x), y: Double(patch.y), width: Double(patch.width), height: Double(patch.height))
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
