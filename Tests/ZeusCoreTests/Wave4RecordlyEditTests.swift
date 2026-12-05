import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 4 Recordly editing, area crop, blur redaction & audio mix")
struct Wave4RecordlyEditTests {
    @Test func cutRangesMergeOverlapsAndMapOutputTimeBackToSource() {
        let trim = RecordlyExportPlan.TimeRange(start: 0, end: 10)
        let cuts = [
            RecordlyCutRange(start: 2.0, end: 4.0),
            RecordlyCutRange(start: 3.5, end: 5.0),
            RecordlyCutRange(start: 7.0, end: 8.0),
        ]
        let kept = RecordlyEditPlanner.keptSegments(within: trim, excluding: cuts)
        #expect(kept.count == 3)
        #expect(kept[0] == RecordlyExportPlan.TimeRange(start: 0, end: 2.0))
        #expect(kept[1] == RecordlyExportPlan.TimeRange(start: 5.0, end: 7.0))
        #expect(kept[2] == RecordlyExportPlan.TimeRange(start: 8.0, end: 10.0))

        // Output t=2.5 falls 0.5 s into segment 1 -> source time 5.5 s.
        #expect(RecordlyEditPlanner.sourceTime(forOutputTime: 2.5, segments: kept) == 5.5)
        // Output t=4.5 falls 0.5 s into segment 2 -> source time 8.5 s.
        #expect(RecordlyEditPlanner.sourceTime(forOutputTime: 4.5, segments: kept) == 8.5)
    }

    @Test func blurRegionsClampCoordinatesAndFilterActiveTimeWindow() {
        let region = RecordlyBlurRegion(x: 0.25, y: 0.1, width: 0.5, height: 0.2, start: 1.0, end: 4.0, radius: 24)
        #expect(!region.isActive(at: 0.5))
        #expect(region.isActive(at: 2.0))
        #expect(!region.isActive(at: 4.5))

        let ci = region.ciRect(in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        #expect(abs(ci.minX - 250) < 0.01)
        #expect(abs(ci.minY - 700) < 0.01) // top-left y=0.1, h=0.2 -> bottom-left y=0.7
        #expect(abs(ci.width - 500) < 0.01)
        #expect(abs(ci.height - 200) < 0.01)
    }

    @Test func verifiedRegionCropClampsToDisplayAndProducesEvenPixels() {
        let crop = RecordlyVerifiedRegionCrop(
            displayID: 42,
            localTopLeftRect: CGRect(x: 100, y: 50, width: 401, height: 301),
            displayWidthPoints: 1440,
            displayHeightPoints: 900,
            backingScale: 2.0
        )
        #expect(crop != nil)
        #expect(crop?.displayID == 42)
        #expect((crop?.outputPixelWidth ?? 1) % 2 == 0)
        #expect((crop?.outputPixelHeight ?? 1) % 2 == 0)

        let invalid = RecordlyVerifiedRegionCrop(
            displayID: 0,
            localTopLeftRect: CGRect(x: 10, y: 10, width: 100, height: 100),
            displayWidthPoints: 1440,
            displayHeightPoints: 900,
            backingScale: 2.0
        )
        #expect(invalid == nil)
    }

    @Test func audioMixClampsGainAndHonorsPerTrackMute() {
        let mix = RecordlyAudioMixSettings(micMuted: true, systemAudioMuted: false, micGain: 5.0, systemAudioGain: 1.4)
        #expect(mix.micGain == 2.0)
        #expect(mix.effectiveMicVolume == 0)
        #expect(abs(mix.effectiveSystemVolume - 1.4) < 0.001)
    }
}
