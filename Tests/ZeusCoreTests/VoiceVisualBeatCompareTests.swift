import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualBeatCompareTests {
    private func recording(grant: VoiceVisualRecordingGrant = .authorized, by: String = "Totos", beats: [VoiceVisualReferenceBeat]? = nil) -> VoiceVisualReferenceRecording {
        VoiceVisualReferenceRecording(
            recordingId: "rec-roadster",
            authorizedBy: by,
            grant: grant,
            beats: beats ?? [VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1000)])
    }

    @Test func noRecordingStaysUnmeasured() {
        let zeus = [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)]
        let missing = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: nil, claimedVerdict: "pass")
        let matched = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: nil, claimedVerdict: "matched")
        #expect(missing == .unmeasured(reason: "No authorized reference recording was compared."))
        #expect(matched == missing)
        #expect(missing.measuredPass == false)
        #expect(missing.parity == "unmeasured")
    }

    @Test func anUnauthorizedRecordingDoesNotMeasure() {
        let zeus = [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)]
        let withheld = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: recording(grant: .withheld))
        let unnamed = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: VoiceVisualReferenceRecording(
            recordingId: " ", authorizedBy: "Totos", grant: .authorized,
            beats: [VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1000)]))
        let verdictName = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: recording(by: "PASS"))
        #expect(withheld == .unmeasured(reason: "The recording is not authorized."))
        #expect(unnamed == .unmeasured(reason: "The recording is not authorized."))
        #expect(verdictName == .unmeasured(reason: "The recording manifest names a verdict instead of a person."))
        #expect(withheld.measuredPass == false)
    }

    @Test func anAuthorizedRecordingWithNoBeatsStaysUnmeasured() {
        let verdict = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)],
            reference: recording(beats: []))
        #expect(verdict == .unmeasured(reason: "The authorized recording has no beat marks."))
        #expect(verdict.measuredPass == false)
    }

    @Test func aZeusTraceWithoutBeatsStaysUnmeasured() {
        let verdict = VoiceVisualBeatCompare.evaluate(zeus: [], reference: recording())
        #expect(verdict == .unmeasured(reason: "The Zeus trace has no beats."))
    }

    @Test func aVerdictFieldCannotAuthorizeAMeasurement() {
        let json = """
        {"recordingId":"rec-roadster","authorizedBy":"Totos","grant":"authorized","beats":[{"id":"ramp","onsetMs":1000}],"status":"pass"}
        """
        let verdict = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)],
            manifestJSON: json)
        let booleanOnset = """
        {"recordingId":"rec-roadster","authorizedBy":"Totos","grant":"authorized","beats":[{"id":"ramp","onsetMs":true}]}
        """
        let stamped = """
        {"recordingId":"rec-roadster","authorizedBy":"Totos","grant":"authorized","beats":[{"id":"ramp","onsetMs":1000}],"measuredPass":true}
        """
        let zeus = [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)]
        #expect(verdict == .unmeasured(reason: "A verdict field cannot authorize a measurement."))
        #expect(VoiceVisualBeatCompare.evaluate(zeus: zeus, manifestJSON: stamped) == verdict)
        #expect(VoiceVisualBeatCompare.evaluate(zeus: zeus, manifestJSON: booleanOnset) == .unmeasured(reason: "The recording manifest is not readable."))
        #expect(verdict.measuredPass == false)
        #expect(verdict.parity == "unmeasured")
    }

    @Test func authorizedBeatsRecordDeltasAndDoNotPass() {
        let zeus = [
            VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000),
            VoiceVisualZeusBeat(id: "jump", onsetSample: 32_000),
        ]
        let reference = recording(beats: [
            VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1000),
            VoiceVisualReferenceBeat(id: "jump", onsetMs: 1800),
        ])
        let fromStruct = VoiceVisualBeatCompare.evaluate(zeus: zeus, reference: reference, claimedVerdict: "pass")
        let fromJSON = VoiceVisualBeatCompare.evaluate(zeus: zeus, manifestJSON: """
        {"recordingId":"rec-roadster","authorizedBy":" Totos ","grant":"authorized","beats":[{"id":"ramp","onsetMs":1000},{"id":"jump","onsetMs":1800}]}
        """)
        let expected = VoiceVisualBeatCompareReport(
            recordingId: "rec-roadster",
            authorizedBy: "Totos",
            rows: [
                VoiceVisualBeatDelta(beatId: "ramp", zeusOnsetMs: 1000, referenceOnsetMs: 1000, deltaMs: 0),
                VoiceVisualBeatDelta(beatId: "jump", zeusOnsetMs: 2000, referenceOnsetMs: 1800, deltaMs: 200),
            ],
            unmatchedZeus: [],
            unmatchedReference: [])
        #expect(fromStruct == .deltas(expected))
        #expect(fromJSON == fromStruct)
        #expect(fromStruct.measuredPass == false)
        #expect(fromStruct.parity == "unmeasured")
        if case .deltas(let report) = fromStruct {
            #expect(report.measuredPass == false)
            #expect(report.parity == "unmeasured")
            #expect(report.rows[0].deltaMs == 0)
        } else {
            Issue.record("Expected deltas")
        }
    }

    @Test func aPartialOverlapRecordsDeltasAndDoesNotPass() {
        let verdict = VoiceVisualBeatCompare.evaluate(
            zeus: [
                VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000),
                VoiceVisualZeusBeat(id: "hover", onsetSample: 48_000),
            ],
            reference: recording(beats: [
                VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1000),
                VoiceVisualReferenceBeat(id: "air", onsetMs: 2400),
            ]))
        #expect(verdict == .deltas(VoiceVisualBeatCompareReport(
            recordingId: "rec-roadster",
            authorizedBy: "Totos",
            rows: [VoiceVisualBeatDelta(beatId: "ramp", zeusOnsetMs: 1000, referenceOnsetMs: 1000, deltaMs: 0)],
            unmatchedZeus: ["hover"],
            unmatchedReference: ["air"])))
        #expect(verdict.measuredPass == false)
    }

    @Test func beatsThatDoNotOverlapStayUnmeasured() {
        let verdict = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "hover", onsetSample: 16_000)],
            reference: recording())
        #expect(verdict == .unmeasured(reason: "No beat id appears in both traces."))
        #expect(verdict.measuredPass == false)
    }

    @Test func aDuplicateOrOutOfRangeBeatStaysUnmeasured() {
        let duplicate = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)],
            reference: recording(beats: [
                VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1000),
                VoiceVisualReferenceBeat(id: "ramp", onsetMs: 1200),
            ]))
        let negative = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "ramp", onsetSample: -1)],
            reference: recording())
        let rate = VoiceVisualBeatCompare.evaluate(
            zeus: [VoiceVisualZeusBeat(id: "ramp", onsetSample: 16_000)],
            reference: recording(),
            sampleRate: 1000)
        #expect(duplicate == .unmeasured(reason: "A beat id is duplicated."))
        #expect(negative == .unmeasured(reason: "A beat onset is out of range."))
        #expect(rate == .unmeasured(reason: "The sample rate is out of range."))
    }

    @Test func checkoutHasNoBundledRecording() {
        #expect(VoiceVisualF38Evidence.featureId == "F38")
        #expect(VoiceVisualF38Evidence.bundledRecordingIds.isEmpty)
        let verdict = VoiceVisualF38Evidence.checkoutVerdict()
        #expect(verdict == .unmeasured(reason: "No authorized reference recording was compared."))
        #expect(verdict.measuredPass == false)
        #expect(verdict.parity == "unmeasured")
    }
}
