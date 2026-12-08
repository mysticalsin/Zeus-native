import Foundation
import Testing
@testable import ZeusCore

@Suite("Canopy face presence and unlock animations")
struct CanopyFaceUnlockTests {
    @Test func faceScanLightSweepsInwardThenOutwardAcrossShoulders() {
        let shoulder = 0.5
        #expect(NotchLightKind.faceScan.duration == 1.5)
        let start = NotchLightMath.segments(.faceScan, progress: 0.1, shoulder: shoulder)
        let mid = NotchLightMath.segments(.faceScan, progress: 0.45, shoulder: shoulder)
        let end = NotchLightMath.segments(.faceScan, progress: 0.85, shoulder: shoulder)
        #expect(start.count == 2)
        #expect(mid.count == 2)
        #expect(end.count == 2)
        for seg in start + mid + end {
            #expect(seg.from >= 0 && seg.from <= 1)
            #expect(seg.to >= 0 && seg.to <= 1)
            #expect(seg.opacity >= 0 && seg.opacity <= 1)
        }
        // Crest sweeps inward toward 0 during the first half, then outward in the second half.
        let startMid = (start[1].from + start[1].to) / 2
        let centerMid = (mid[1].from + mid[1].to) / 2
        let endMid = (end[1].from + end[1].to) / 2
        #expect(centerMid < startMid)
        #expect(endMid > centerMid)
    }

    @Test func faceConfirmedLightRadiatesOutwardAlongArms() {
        let shoulder = 0.45
        #expect(NotchLightKind.faceConfirmed.duration == 1.3)
        let early = NotchLightMath.segments(.faceConfirmed, progress: 0.15, shoulder: shoulder)
        let peak = NotchLightMath.segments(.faceConfirmed, progress: 0.55, shoulder: shoulder)
        let fading = NotchLightMath.segments(.faceConfirmed, progress: 0.92, shoulder: shoulder)
        #expect(early.count == 2)
        #expect(peak.count == 2)
        #expect(peak[1].to > early[1].to)
        #expect(fading[1].opacity < peak[1].opacity)
    }

    @Test func canopyFaceAndUnlockCuesHaveExpectedDurations() {
        #expect(NotchCue.facePresence(title: "Checking face", symbol: "faceid", recognized: false).duration == 2.6)
        #expect(NotchCue.facePresence(title: "Face recognized", symbol: "faceid", recognized: true).duration == 2.2)
        #expect(NotchCue.macUnlocked(title: "Unlocked").duration == 2.2)
    }

    @Test func pausedNoFaceHasActionableHintWhilePausedLaunchStaysPlain() {
        let noFaceHint = FacePresenceStatus.hint(for: .paused(.noFace))
        #expect(noFaceHint != nil)
        #expect(noFaceHint?.isEmpty == false)
        #expect(noFaceHint?.contains("\u{2014}") == false)
        #expect(FacePresenceStatus.hint(for: .paused(.launch)) == nil)
    }
}
