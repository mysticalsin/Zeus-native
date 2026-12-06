import Foundation
import Testing
@testable import ZeusCore

@Suite("Music and Record surface affordances")
struct SurfaceAffordanceTests {
    @Test func selectedFillIsTheTopBarCapsule() {
        #expect(SurfaceAffordance.fillOpacity == 0.30)
        #expect(SurfaceAffordance.strokeOpacity == 0.50)
        #expect(SurfaceAffordance.fill(selected: true) == 0.30)
        #expect(SurfaceAffordance.stroke(selected: true) == 0.50)
        #expect(SurfaceAffordance.stroke(selected: true) > SurfaceAffordance.fill(selected: true))
        #expect(SurfaceAffordance.spoken(true) == "on")
        #expect(SurfaceAffordance.showsCheck(selected: true))
    }

    @Test func anUnselectedControlHasNoCapsule() {
        #expect(SurfaceAffordance.fill(selected: false) == 0)
        #expect(SurfaceAffordance.stroke(selected: false) == 0)
        #expect(SurfaceAffordance.spoken(false) == "off")
        #expect(!SurfaceAffordance.showsCheck(selected: false))
    }

    @Test func aSeekableLineShowsThePlayhead() {
        #expect(PlayheadAffordance.showsKnob(seekable: true))
        #expect(PlayheadAffordance.barHeight(seekable: true) == PlayheadAffordance.seekableBar)
        #expect(PlayheadAffordance.knob == 11)
    }

    @Test func aPassiveLineHasNoPlayhead() {
        #expect(!PlayheadAffordance.showsKnob(seekable: false))
        #expect(PlayheadAffordance.barHeight(seekable: false) == PlayheadAffordance.restingBar)
        #expect(PlayheadAffordance.restingBar < PlayheadAffordance.seekableBar)
    }

    @Test func thePlayheadStaysInsideTheLine() {
        #expect(PlayheadAffordance.knobOrigin(fraction: 0, width: 200) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: 0.5, width: 200) == 100 - 5.5)
        let end = PlayheadAffordance.knobOrigin(fraction: 1, width: 200)
        #expect(end == 200 - PlayheadAffordance.knob)
        #expect(end >= 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: -1, width: 200) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: 4, width: 200) == 200 - PlayheadAffordance.knob)
    }

    @Test func aNonFiniteLineHasNoPlayheadOffset() {
        #expect(PlayheadAffordance.knobOrigin(fraction: 0.5, width: 0) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: 0.5, width: -4) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: .nan, width: 200) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: 0.2, width: .infinity) == 0)
        #expect(PlayheadAffordance.knobOrigin(fraction: .infinity, width: 200) == 0)
    }

    @Test func recordingRedIsOnlyTheLiveStopSquare() {
        #expect(RecordAffordance.glyph(.recording) == .stopSquare)
        #expect(RecordAffordance.usesRecordingRed(.recording))
        #expect(RecordAffordance.headline(.recording, remaining: 0) == "Stop")
        #expect(RecordAffordance.enabled(.recording, canRecord: false))
        let quiet: [RecordAffordance.Phase] = [.idle, .countdown, .starting, .stopping]
        for phase in quiet {
            #expect(!RecordAffordance.usesRecordingRed(phase))
        }
        #expect(RecordAffordance.glyph(.idle) == .recordDot)
        #expect(RecordAffordance.glyph(.countdown) == .cancel)
        #expect(RecordAffordance.headline(.countdown, remaining: 2) == "Starting in 2")
        #expect(RecordAffordance.headline(.countdown, remaining: 9) == "Starting in 3")
        #expect(RecordAffordance.headline(.countdown, remaining: 0) == "Starting in 1")
    }

    @Test func savingIsTheQuietSquare() {
        #expect(RecordAffordance.glyph(.stopping) == .quietSquare)
        #expect(!RecordAffordance.usesRecordingRed(.stopping))
        #expect(RecordAffordance.headline(.stopping, remaining: 1) == "Saving")
        #expect(!RecordAffordance.enabled(.stopping, canRecord: true))
        #expect(RecordAffordance.headline(.starting, remaining: 3) == "Starting")
        #expect(RecordAffordance.enabled(.idle, canRecord: true))
        #expect(!RecordAffordance.enabled(.idle, canRecord: false))
    }

    @Test func aSelectedChipNeverUsesRecordingRed() {
        #expect(!RecordAffordance.chipUsesRecordingRed(selected: true))
        #expect(!RecordAffordance.chipUsesRecordingRed(selected: false))
    }
}
