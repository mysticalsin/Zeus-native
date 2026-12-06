import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualBeatCompareTests {
    private let checkoutTip = "0123456789abcdef0123456789abcdef01234567"
    private let otherTip = "fedcba9876543210fedcba9876543210fedcba98"

    @Test func aTipExactTraceCompareStaysUnmeasured() throws {
        let reference = [mark("ramp", "jump", 0), mark("thrust", "hover", 500)]
        let candidate = [mark("ramp", "jump", 40), mark("thrust", "hover", 500)]
        let report = try VoiceVisualBeatCompare.compare(reference: reference, candidate: candidate,
                                                         checkoutTip: checkoutTip, citedTip: checkoutTip)
        #expect(report.citation == "unmeasured")
        #expect(report.referenceParity == "unmeasured")
        #expect(report.tipExact)
        #expect(report.structureAgrees)
        #expect(report.maxOnsetErrorMs == 40)
        #expect(report.missing.isEmpty)
        #expect(report.extra.isEmpty)
        #expect(!report.orderChanged)
        #expect(!report.phraseChanged)
        #expect(report.citation == VoiceVisualBeatCompare.parity)
    }

    @Test func aSoftDigestVoidsTheCitation() throws {
        let beats = [mark("ramp", "jump", 0), mark("thrust", "hover", 500)]
        let report = try VoiceVisualBeatCompare.compare(reference: beats, candidate: beats,
                                                         checkoutTip: checkoutTip, citedTip: checkoutTip,
                                                         digest: .soft)
        #expect(report.citation == "void")
        #expect(report.referenceParity == "unmeasured")
        #expect(!report.tipExact)
        #expect(!report.structureAgrees)
        #expect(report.maxOnsetErrorMs == 0)
        let shifted = try VoiceVisualBeatCompare.compare(reference: beats, candidate: beats,
                                                          checkoutTip: checkoutTip, citedTip: otherTip)
        #expect(shifted.citation == "void")
        #expect(!shifted.tipExact)
        #expect(!shifted.structureAgrees)
        #expect(shifted.tip == otherTip)
    }

    @Test func aMissingLateOrReorderedBeatDoesNotAgree() throws {
        let reference = [mark("ramp", "jump", 0), mark("thrust", "hover", 500), mark("label", "force", 800)]
        let missing = [mark("ramp", "jump", 0), mark("thrust", "hover", 541)]
        let gap = try VoiceVisualBeatCompare.compare(reference: reference, candidate: missing,
                                                      checkoutTip: checkoutTip, citedTip: checkoutTip)
        #expect(gap.citation == "unmeasured")
        #expect(!gap.structureAgrees)
        #expect(gap.missing == ["label"])
        #expect(gap.maxOnsetErrorMs == 41)
        let swapped = [mark("thrust", "hover", 500), mark("ramp", "jump", 0), mark("label", "force", 800)]
        let order = try VoiceVisualBeatCompare.compare(reference: reference, candidate: swapped,
                                                        checkoutTip: checkoutTip, citedTip: checkoutTip)
        #expect(order.orderChanged)
        #expect(!order.structureAgrees)
        #expect(order.citation == "unmeasured")
        let renamed = [mark("ramp", "jump", 0), mark("thrust", "other", 500), mark("label", "force", 800)]
        let phrase = try VoiceVisualBeatCompare.compare(reference: reference, candidate: renamed,
                                                         checkoutTip: checkoutTip, citedTip: checkoutTip)
        #expect(phrase.phraseChanged)
        #expect(!phrase.structureAgrees)
    }

    @Test func marksFollowCueOrderAndABadTipIsRefused() throws {
        let events = [
            VoiceVisualEvent(sessionId: "s", turnId: "t", generationId: "g", sequence: 0, type: .textSegment,
                             payload: .text("spoken", phraseId: "jump")),
            cue(sequence: 1, id: "thrust", phrase: "hover", at: 500),
            cue(sequence: 2, id: "ramp", phrase: "jump", at: 0),
        ]
        let marks = try VoiceVisualBeatCompare.marks(in: events)
        #expect(marks.map(\.id) == ["thrust", "ramp"])
        #expect(marks.map(\.atMs) == [500, 0])
        #expect(throws: VoiceVisualFailure.outOfRange("checkoutTip")) {
            try VoiceVisualBeatCompare.compare(reference: marks, candidate: marks,
                                                checkoutTip: "HEAD", citedTip: "HEAD")
        }
        #expect(throws: VoiceVisualFailure.missingField("beats")) {
            try VoiceVisualBeatCompare.marks(in: [
                VoiceVisualEvent(sessionId: "s", turnId: "t", generationId: "g", sequence: 0, type: .completion)
            ])
        }
        #expect(throws: VoiceVisualFailure.missingField("phraseId")) {
            try VoiceVisualBeatCompare.marks(in: [cue(sequence: 0, id: "ramp", phrase: nil, at: 0)])
        }
    }

    private func mark(_ id: String, _ phrase: String, _ at: Int) -> VoiceVisualBeatMark {
        VoiceVisualBeatMark(id: id, phraseId: phrase, atMs: at)
    }

    private func cue(sequence: Int, id: String, phrase: String?, at: Int) -> VoiceVisualEvent {
        VoiceVisualEvent(sessionId: "s", turnId: "t", generationId: "g", sequence: sequence, type: .visualCue,
                         payload: .cue(VoiceVisualCue(cueId: id, phraseId: phrase, atMs: at, durationMs: 400, ops: [])))
    }
}
