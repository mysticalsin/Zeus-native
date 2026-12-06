import Foundation
import Testing
@testable import ZeusCore

@Suite struct HeyClickyParityTests {
    @Test func theParityHarnessRefusesAMeasuredPassWithoutARecording() throws {
        for id in [nil, "", "heyClicky-2026-12-06"] {
            let report = try HeyClickyParityHarness.report(recordingId: id)
            #expect(report.measuredPass == false)
            #expect(report.matched == false)
            #expect(report.referenceStatus == "unmeasured")
            #expect(report.recordingAuthorized == false)
            let reference = try #require(report.matrix.first { $0.id == "hey-F38" })
            #expect(reference.verdict == .unmeasured)
            #expect(reference.referenceStatus == "unmeasured")
            #expect(reference.evidence == "unmeasured")
        }
        #expect(HeyClickyParityHarness.authorizedRecordingIds.isEmpty)
        #expect(HeyClickyHolds.softDigestsAdded == false)
        #expect(HeyClickyHolds.menuBarToolkit754Implemented == false)
        #expect(HeyClickyHolds.cap3Restored == false)
        #expect(HeyClickyHolds.metisChanged == false)
        #expect(HeyClickyHolds.inventRemeasurePerformed == false)
        #expect(HeyClickyBudgets.evidence == "proposed")
        #expect(HeyClickyBudgets.cueOnsetMs == 80)
        let forbidden = Set(["matched", "pass", "measuredPass", "PASS"])
        #expect(HeyClickyFixtureVerdict.allCases.allSatisfy { !forbidden.contains($0.rawValue) })
    }

    @Test func aPhraseStartIsInsideTheOnsetBudgetAndALateSampleStaysLate() throws {
        let report = try HeyClickyParityHarness.report()
        #expect(report.matrix.first { $0.id == "hey-onset" }?.verdict == .withinProposedBudget)
        #expect(report.matrix.first { $0.id == "hey-late" }?.verdict == .refused)
        #expect(report.matrix.first { $0.id == "hey-cancel" }?.verdict == .refused)

        var clock = try VoiceVisualFakeClock(sampleRate: 16_000, generationId: "parity")
        let spans = try VoiceVisualFakeClock.spans(VoiceVisualRoadsterFixture.phrases.map { ($0.id, $0.sampleCount) })
        let events = try VoiceVisualRoadsterFixture.events(generationId: "parity")
        #expect(spans.count == events.count)
        for pair in zip(spans, events) {
            try clock.seek(to: pair.0.startSample)
            let error = try #require(clock.onsetErrorMs(pair.0))
            #expect(error <= HeyClickyBudgets.cueOnsetMs)
            let cue = try #require(pair.1.cue)
            #expect(cue.atMs == clock.playheadMs)
            #expect(clock.timing(atMs: cue.atMs, durationMs: cue.durationMs) == .due(onsetErrorMs: error))
        }
        let cue = try #require(events[0].cue)
        let lateSamples = HeyClickyParityHarness.samplesPastCue(atMs: cue.atMs, durationMs: cue.durationMs, sampleRate: 16_000)
        try clock.seek(to: lateSamples)
        guard case .late = clock.timing(atMs: cue.atMs, durationMs: cue.durationMs) else {
            Issue.record("a sample past the cue window must stay late")
            return
        }
        clock.cancelGeneration()
        #expect(clock.timing(atMs: cue.atMs, durationMs: cue.durationMs) == .dropped)
    }

    @Test func theRoadsterHookIsNotClippedToTheShortOverlayCap() throws {
        let events = try VoiceVisualRoadsterFixture.events()
        #expect(events.count == 7)
        #expect(HeyClickyBudgets.shortOverlayMarks == TalkDraw.maxMarks)
        #expect(HeyClickyBudgets.shortOverlayMarks == 6)
        #expect(events.count > HeyClickyBudgets.shortOverlayMarks)
        let report = try HeyClickyParityHarness.report()
        let row = try #require(report.matrix.first { $0.id == "hey-mark-cap" })
        #expect(row.verdict == .withinProposedBudget)
        #expect(row.referenceStatus == "unmeasured")
        #expect(row.detail.contains("does not drop"))
    }

    @Test func theMasterMatrixKeepsEveryReferenceUnmeasured() throws {
        let report = try HeyClickyParityHarness.report(recordingId: "not-authorized")
        let ids = report.matrix.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(report.matrix.allSatisfy { $0.referenceStatus == "unmeasured" })
        #expect(report.matrix.allSatisfy { $0.verdict != .outsideProposedBudget })
        let composer = try #require(report.matrix.first { $0.id == "hey-composer" })
        #expect(composer.verdict == .withinProposedBudget)
        #expect(composer.evidence == "proposed")
        let grounding = try VoiceVisualComposerGrounding(
            targetId: "message-composer", captureRevision: 7, x: -1200, y: 40,
            width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(
            grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt()
        #expect(deviation.median <= HeyClickyBudgets.composerEdgeMedianPt)
        #expect(deviation.max <= HeyClickyBudgets.composerEdgeMaxPt)
        #expect(abs(outline.cornerRadiusPt - grounding.cornerRadiusPt) <= HeyClickyBudgets.cornerRadiusDeltaPt)
        #expect(outline.sendsMessage == false)
        #expect(outline.passiveClickThrough)
        for hold in ["hey-hold-soft-digests", "hey-hold-754", "hey-hold-cap3", "hey-hold-metis", "hey-hold-remeasure"] {
            #expect(report.matrix.first { $0.id == hold }?.verdict == .held)
        }
        #expect(HeyClickyParityHarness.evidenceNote.contains("unmeasured"))
        #expect(!HeyClickyParityHarness.evidenceNote.localizedCaseInsensitiveContains("measured pass"))
        #expect(report.matrix.allSatisfy { !["matched", "pass", "measuredPass"].contains($0.verdict.rawValue) })
    }
}
