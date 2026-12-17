import Foundation
import Testing
@testable import ZeusCore

/// Voice ID, the pure part: the voiceprint, the threshold and verdict, the speech-seconds gate, the enrolment plan
/// and how a verdict reaches the wake word (fails open) and a spoken approval (fails closed). Everything here is
/// synthetic: generated tones, silence and hand-built vectors. No microphone, no model, no file.
@Suite("Voice ID")
struct VoiceIDTests {
    // MARK: Synthetic data

    static let rate = 16_000

    static func tone(_ seconds: Double, hz: Double = 220, amplitude: Float = 0.3) -> [Float] {
        (0..<Int(seconds * Double(rate))).map { amplitude * Float(sin(2 * Double.pi * hz * Double($0) / Double(rate))) }
    }

    static func silence(_ seconds: Double) -> [Float] {
        [Float](repeating: 0, count: Int(seconds * Double(rate)))
    }

    /// A unit vector along one axis.
    static func axis(_ index: Int, dimension: Int = VoicePrint.dimension) -> [Float] {
        var vector = [Float](repeating: 0, count: dimension)
        vector[index] = 1
        return vector
    }

    /// A unit vector whose cosine with `axis(0)` is `cosine`.
    static func embedding(cosine: Float) -> [Float] {
        var vector = axis(0)
        vector[0] = cosine
        vector[1] = (1 - cosine * cosine).squareRoot()
        return vector
    }

    /// A reproducible, non-unit vector (the model's raw output is not unit length).
    static func scattered(seed: Int, scale: Float = 3) -> [Float] {
        var state = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407
        return (0..<VoicePrint.dimension).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (Float(state >> 40) / Float(1 << 24) - 0.5) * scale
        }
    }

    /// Three clips of one voice: the same direction plus a little reproducible noise.
    static func sameVoice(seed: Int) -> [Float] {
        let noise = scattered(seed: seed)
        let length = noise.reduce(0) { $0 + $1 * $1 }.squareRoot()
        var vector = noise.map { $0 / length * 0.3 }
        vector[0] += 1
        return vector
    }

    static func length(_ vector: [Float]) -> Float { vector.reduce(0) { $0 + $1 * $1 }.squareRoot() }

    struct EmbedderFailure: Error {}

    // MARK: Threshold boundary

    @Test func theThresholdIsInclusiveAndEitherSideOfItIsDecided() {
        let policy = VoiceIDPolicy()
        #expect(policy.threshold == 0.5)
        #expect(policy.verdict(score: 0.5) == .match)
        #expect(policy.verdict(score: Float(0.5).nextDown) == .mismatch)
        #expect(policy.verdict(score: Float(0.5).nextUp) == .match)
        #expect(policy.verdict(score: 1) == .match)
        #expect(policy.verdict(score: -1) == .mismatch)
        #expect(policy.verdict(score: 0) == .mismatch)
    }

    @Test func noScoreOrANonNumberIsUnjudgedNeverAMatch() {
        let policy = VoiceIDPolicy()
        #expect(policy.verdict(score: nil) == .unjudged)
        #expect(policy.verdict(score: .nan) == .unjudged)
        #expect(policy.verdict(score: .infinity) == .unjudged)
    }

    @Test func aBrokenThresholdFallsBackToTheDefault() {
        #expect(VoiceIDPolicy(threshold: .nan).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(threshold: 0).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(threshold: 1.5).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(threshold: 0.45).threshold == 0.45)
    }

    @Test func syntheticEmbeddingsAtTheBoundaryScoreOnTheRightSide() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        let policy = VoiceIDPolicy()
        let above = try #require(print.cosine(to: Self.embedding(cosine: 0.51)))
        let below = try #require(print.cosine(to: Self.embedding(cosine: 0.49)))
        #expect(abs(above - 0.51) < 1e-5)
        #expect(abs(below - 0.49) < 1e-5)
        #expect(policy.verdict(score: above) == .match)
        #expect(policy.verdict(score: below) == .mismatch)
    }

    @Test func cosineIgnoresTheLengthOfTheEmbedding() throws {
        let print = try #require(VoicePrint(embedding: Self.scattered(seed: 1)))
        let probe = Self.scattered(seed: 2)
        let scaled = probe.map { $0 * 7 }
        let first = try #require(print.cosine(to: probe))
        let second = try #require(print.cosine(to: scaled))
        #expect(abs(first - second) < 1e-5)
    }

    @Test func aWrongSizedOrNonFiniteEmbeddingHasNoScore() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        #expect(print.cosine(to: [1, 0, 0]) == nil)
        #expect(print.cosine(to: [Float](repeating: 0, count: VoicePrint.dimension)) == nil)
        var bad = Self.axis(0); bad[5] = .nan
        #expect(print.cosine(to: bad) == nil)
        #expect(VoicePrint(embedding: bad) == nil)
        #expect(VoicePrint(embedding: []) == nil)
    }

    // MARK: Speech seconds

    @Test func aToneIsCountedAndSilenceIsNot() {
        #expect(abs(SpeechSeconds.seconds(samples: Self.tone(1.5)) - 1.5) < 0.05)
        #expect(SpeechSeconds.seconds(samples: Self.silence(3)) == 0)
        #expect(SpeechSeconds.seconds(samples: []) == 0)
    }

    @Test func aShortWordInALongSilentClipIsStillShort() {
        let clip = Self.tone(0.4) + Self.silence(1.6)
        let seconds = SpeechSeconds.seconds(samples: clip)
        #expect(abs(seconds - 0.4) < 0.05)
        #expect(seconds < SpeechSeconds.minimum)
    }

    @Test func roomHissBelowTheFloorIsNotSpeech() {
        let hiss = Self.tone(2, hz: 3_000, amplitude: 0.001)
        #expect(SpeechSeconds.seconds(samples: hiss) == 0)
    }

    @Test func theMinimumIsEightTenthsOfASecond() {
        #expect(SpeechSeconds.minimum == 0.8)
        #expect(SpeechSeconds.seconds(samples: Self.tone(0.7)) < SpeechSeconds.minimum)
        #expect(SpeechSeconds.seconds(samples: Self.tone(0.9)) >= SpeechSeconds.minimum)
    }

    @Test func underEightTenthsOfSpeechIsUnjudgedAndTheModelIsNeverAsked() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        var asked = 0
        let verdict = VoiceIDPolicy().judge(samples: Self.tone(0.5) + Self.silence(2), print: print) { _ in
            asked += 1
            return Self.axis(0)
        }
        #expect(verdict == .unjudged)
        #expect(asked == 0)
        let silent = VoiceIDPolicy().judge(samples: Self.silence(3), print: print) { _ in asked += 1; return Self.axis(0) }
        #expect(silent == .unjudged)
        #expect(asked == 0)
    }

    @Test func enoughSpeechIsJudgedAgainstThePrint() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        let policy = VoiceIDPolicy()
        let owner = policy.judge(samples: Self.tone(1.2), print: print) { _ in Self.embedding(cosine: 0.5) }
        let stranger = policy.judge(samples: Self.tone(1.2), print: print) { _ in Self.embedding(cosine: 0.1) }
        #expect(owner == .match)
        #expect(stranger == .mismatch)
    }

    // MARK: Enrolment mean

    @Test func theEnrolmentMeanIsUnitLengthWhateverTheClipLengthsOfTheRawVectors() throws {
        let clips = [Self.scattered(seed: 11, scale: 3), Self.scattered(seed: 12, scale: 40), Self.scattered(seed: 13, scale: 0.01)]
        let print = try #require(VoicePrint.enrolled(from: clips))
        #expect(abs(Self.length(print.vector) - 1) < 1e-5)
        #expect(print.vector.count == VoicePrint.dimension)
    }

    @Test func eachClipCountsEquallyInTheMean() throws {
        // A loud clip must not outweigh a quiet one: the mean of unit vectors, not of raw ones.
        let print = try #require(VoicePrint.enrolled(from: [Self.axis(0).map { $0 * 100 }, Self.axis(1)]))
        #expect(abs(print.vector[0] - print.vector[1]) < 1e-5)
        #expect(abs(print.vector[0] - Float(0.5).squareRoot()) < 1e-5)
    }

    @Test func noClipsOrAnUnusableClipMakesNoPrint() {
        #expect(VoicePrint.enrolled(from: []) == nil)
        #expect(VoicePrint.enrolled(from: [Self.axis(0), [1, 2, 3]]) == nil)
        #expect(VoicePrint.enrolled(from: [Self.axis(0), [Float](repeating: 0, count: VoicePrint.dimension)]) == nil)
        // Opposite voices cancel to nothing: there is no direction to keep.
        #expect(VoicePrint.enrolled(from: [Self.axis(0), Self.axis(0).map { -$0 }]) == nil)
    }

    @Test func aPrintRoundTripsThroughJSONAndHasNoOtherField() throws {
        let print = try #require(VoicePrint.enrolled(from: [Self.scattered(seed: 3), Self.scattered(seed: 4)]))
        let data = try JSONEncoder().encode(print)
        #expect(try JSONDecoder().decode(VoicePrint.self, from: data) == print)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["vector"])
    }

    // MARK: Enrolment plan

    @Test func theEnrolmentAsksForThreeClipsAndFinishesOnlyAfterThem() throws {
        var plan = VoiceEnrollmentPlan()
        #expect(VoiceEnrollmentPlan.clipCount == 3)
        #expect(VoiceEnrollmentPlan.lines.count == 3)
        #expect(plan.step == .read(index: 0, of: 3, line: VoiceEnrollmentPlan.lines[0]))
        #expect(plan.finish() == nil)
        for index in 0..<3 {
            #expect(plan.step == .read(index: index, of: 3, line: VoiceEnrollmentPlan.lines[index]))
            #expect(plan.offer(samples: Self.tone(2), embedding: Self.sameVoice(seed: 20 + index)) == .accepted)
        }
        #expect(plan.step == .complete)
        let print = try #require(plan.finish())
        #expect(abs(Self.length(print.vector) - 1) < 1e-5)
    }

    @Test func aTooShortOrUnreadableClipIsAskedAgainAndKeepsTheStep() {
        var plan = VoiceEnrollmentPlan()
        #expect(plan.offer(samples: Self.tone(0.4) + Self.silence(2), embedding: Self.scattered(seed: 1)) == .tooShort)
        #expect(plan.offer(samples: Self.silence(2), embedding: Self.scattered(seed: 1)) == .tooShort)
        #expect(plan.offer(samples: Self.tone(2), embedding: nil) == .unreadable)
        #expect(plan.offer(samples: Self.tone(2), embedding: [1, 2]) == .unreadable)
        #expect(plan.step == .read(index: 0, of: 3, line: VoiceEnrollmentPlan.lines[0]))
        #expect(plan.accepted == 0)
    }

    @Test func aFinishedPlanTakesNoMoreClips() {
        var plan = VoiceEnrollmentPlan()
        for index in 0..<3 { _ = plan.offer(samples: Self.tone(2), embedding: Self.scattered(seed: index)) }
        #expect(plan.offer(samples: Self.tone(2), embedding: Self.scattered(seed: 9)) == .alreadyComplete)
        #expect(plan.accepted == 3)
    }

    @Test func theLinesCarryNoDashAndAskForTheWakePhrase() {
        for line in VoiceEnrollmentPlan.lines {
            #expect(!line.contains("\u{2014}"))
            #expect(line.lowercased().contains("zeus"))
        }
    }

    // MARK: Threshold calibration

    @Test func theThresholdIsTheWeakestSelfScoreMinusTheMarginInsideTheRange() {
        // Capped at the default until it is measured on real voices: never looser than 0.4, never stricter than 0.5.
        #expect(VoiceIDPolicy.calibratedThreshold(selfScores: [0.9, 0.8, 0.95]) == 0.5)
        #expect(abs(VoiceIDPolicy.calibratedThreshold(selfScores: [0.55, 0.9, 0.7]) - 0.45) < 1e-6)
        #expect(VoiceIDPolicy.calibratedThreshold(selfScores: [0.4, 0.9]) == 0.4)
        #expect(VoiceIDPolicy.thresholdRange == 0.4...0.5)
        #expect(VoiceIDPolicy.calibratedThreshold(selfScores: []) == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy.calibratedThreshold(selfScores: [0.8, .nan]) == VoiceIDPolicy.defaultThreshold)
    }

    @Test func eachClipIsScoredAgainstTheMeanOfTheOtherTwo() throws {
        var plan = VoiceEnrollmentPlan()
        #expect(plan.selfScores() == nil)
        for index in 0..<3 { _ = plan.offer(samples: Self.tone(2), embedding: Self.sameVoice(seed: 30 + index)) }
        let scores = try #require(plan.selfScores())
        #expect(scores.count == 3)
        #expect(scores.allSatisfy { $0 > 0.9 && $0 <= 1 })
        guard case .enrolled(let print) = plan.outcome else { Issue.record("expected an enrolment"); return }
        #expect(print.threshold == 0.5)
        #expect(plan.finish() == print)
    }

    @Test func clipsThatDoNotSoundAlikeRefuseTheEnrolment() {
        var plan = VoiceEnrollmentPlan()
        for index in 0..<3 { _ = plan.offer(samples: Self.tone(2), embedding: Self.axis(index)) }
        #expect(plan.outcome == .inconsistent)
        #expect(plan.finish() == nil)
    }

    @Test func oneOddClipOutOfThreeRefusesTheEnrolment() {
        var plan = VoiceEnrollmentPlan()
        _ = plan.offer(samples: Self.tone(2), embedding: Self.sameVoice(seed: 1))
        _ = plan.offer(samples: Self.tone(2), embedding: Self.sameVoice(seed: 2))
        _ = plan.offer(samples: Self.tone(2), embedding: Self.axis(5))
        #expect(plan.outcome == .inconsistent)
    }

    @Test func anIncompletePlanHasNoOutcomeYet() {
        var plan = VoiceEnrollmentPlan()
        _ = plan.offer(samples: Self.tone(2), embedding: Self.sameVoice(seed: 1))
        #expect(plan.outcome == .incomplete)
    }

    @Test func aStoredThresholdIsUsedAndAMissingOrBrokenOneFallsBackToTheDefault() throws {
        let tuned = try #require(VoicePrint(embedding: Self.axis(0), threshold: 0.42))
        #expect(VoiceIDPolicy(for: tuned).threshold == 0.42)
        #expect(VoiceIDPolicy(for: try #require(VoicePrint(embedding: Self.axis(0)))).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(VoiceIDPolicy(for: nil).threshold == VoiceIDPolicy.defaultThreshold)
        #expect(try #require(VoicePrint(embedding: Self.axis(0), threshold: .nan)).threshold == nil)
        #expect(try #require(VoicePrint(embedding: Self.axis(0), threshold: 7)).threshold == nil)
        let data = try JSONEncoder().encode(tuned)
        #expect(try JSONDecoder().decode(VoicePrint.self, from: data) == tuned)
        let old = Data(#"{"vector":[\#(Self.axis(0).map { String($0) }.joined(separator: ","))]}"#.utf8)
        #expect(try JSONDecoder().decode(VoicePrint.self, from: old).threshold == nil)
    }

    // MARK: Trimming to the wake phrase

    @Test func trimmingDropsRoomAudioBeforeTheWindowAndSilenceAfterIt() {
        let pad = Int(VoiceIDTrim.padSeconds * Double(Self.rate))
        // 1 s of someone else talking, 0.5 s quiet, 1 s of the wake phrase, 2 s of silence.
        let clip = Self.tone(1, hz: 440) + Self.silence(0.5) + Self.tone(1) + Self.silence(2)
        let windowStart = Self.rate + Self.rate / 2
        let trimmed = VoiceIDTrim.window(samples: clip, windowStart: windowStart)
        #expect(trimmed.count <= Self.rate + 2 * pad + 640)
        #expect(trimmed.count >= Self.rate)
        #expect(SpeechSeconds.seconds(samples: trimmed) > 0.9)
    }

    @Test func withoutAWindowTheTrimStillCutsLeadingAndTrailingSilence() {
        let clip = Self.silence(1) + Self.tone(1) + Self.silence(3)
        let trimmed = VoiceIDTrim.window(samples: clip, windowStart: nil)
        let pad = Int(VoiceIDTrim.padSeconds * Double(Self.rate))
        #expect(trimmed.count <= Self.rate + 2 * pad + 640)
        #expect(SpeechSeconds.seconds(samples: trimmed) > 0.9)
    }

    @Test func aWindowStartOutsideTheClipIsClampedAndSilenceTrimsToNothing() {
        let clip = Self.tone(1)
        #expect(VoiceIDTrim.window(samples: clip, windowStart: -500).count == clip.count)
        #expect(VoiceIDTrim.window(samples: clip, windowStart: clip.count + 10).isEmpty)
        #expect(VoiceIDTrim.window(samples: Self.silence(2), windowStart: nil).isEmpty)
        #expect(VoiceIDTrim.window(samples: [], windowStart: 0).isEmpty)
    }

    @Test func theVoicedRangeSpansFirstToLastVoicedFrame() {
        let clip = Self.silence(1) + Self.tone(1) + Self.silence(1)
        let range = SpeechSeconds.voicedRange(samples: clip)
        #expect(range != nil)
        #expect(abs((range?.lowerBound ?? 0) - Self.rate) <= 320)
        #expect(abs((range?.upperBound ?? 0) - 2 * Self.rate) <= 320)
        #expect(SpeechSeconds.voicedRange(samples: Self.silence(2)) == nil)
    }

    // MARK: Wake fails open

    @Test func aBrokenEmbedderIsUnjudgedNotAnError() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        let verdict = VoiceIDPolicy().judge(samples: Self.tone(2), print: print) { _ in throw EmbedderFailure() }
        #expect(verdict == .unjudged)
    }

    @Test func anEmbedderThatReturnsNothingOrJunkIsUnjudged() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        let policy = VoiceIDPolicy()
        #expect(policy.judge(samples: Self.tone(2), print: print) { _ in nil } == .unjudged)
        #expect(policy.judge(samples: Self.tone(2), print: print) { _ in [1, 2, 3] } == .unjudged)
        #expect(policy.judge(samples: Self.tone(2), print: nil) { _ in Self.axis(0) } == .unjudged)
    }

    @Test func theWakeWordHearsEveryoneUnlessItIsSureItIsNotTheOwner() {
        #expect(VoiceIDPolicy.wakeAdmits(.match))
        #expect(VoiceIDPolicy.wakeAdmits(.unjudged))
        #expect(VoiceIDPolicy.wakeAdmits(nil))
        #expect(!VoiceIDPolicy.wakeAdmits(.mismatch))
    }

    @Test func aBrokenModelNeverDeafensTheWakeWord() throws {
        let print = try #require(VoicePrint(embedding: Self.axis(0)))
        let verdict = VoiceIDPolicy().judge(samples: Self.tone(2), print: print) { _ in throw EmbedderFailure() }
        #expect(VoiceIDPolicy.wakeAdmits(verdict))
    }

    // MARK: Approval fails closed

    @Test func aMismatchedSpokenApprovalKeepsTheCard() {
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "card-a", displayedCardID: "card-a", voice: .mismatch))
    }

    @Test func anUnjudgedSpokenApprovalKeepsTheCard() {
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "card-a", displayedCardID: "card-a", voice: .unjudged))
    }

    @Test func aMatchedSpokenApprovalStillNeedsTheSameCard() {
        #expect(SpokenApprovalCapture.applies(capturedCardID: "card-a", displayedCardID: "card-a", voice: .match))
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "card-a", displayedCardID: "card-b", voice: .match))
        #expect(!SpokenApprovalCapture.applies(capturedCardID: nil, displayedCardID: "card-a", voice: .match))
    }

    @Test func onlyAMatchAdmitsAnApproval() {
        #expect(VoiceIDPolicy.approvalAdmits(.match))
        #expect(!VoiceIDPolicy.approvalAdmits(.unjudged))
        #expect(!VoiceIDPolicy.approvalAdmits(.mismatch))
    }

    // MARK: Off changes nothing

    @Test func withVoiceIDOffTheApprovalRuleIsExactlyTheOldOne() {
        for (captured, displayed) in [("a", "a"), ("a", "b"), (nil, "a"), ("a", nil), (nil, nil)] as [(String?, String?)] {
            let old = captured != nil && displayed != nil && captured == displayed
            #expect(SpokenApprovalCapture.applies(capturedCardID: captured, displayedCardID: displayed) == old)
            #expect(SpokenApprovalCapture.applies(capturedCardID: captured, displayedCardID: displayed, voice: nil) == old)
        }
    }

    @Test func withVoiceIDOffTheWakeWordAdmitsEverything() {
        #expect(VoiceIDPolicy.wakeAdmits(nil))
        #expect(VoiceIDPolicy.approvalAdmits(nil))
    }

    @Test func theSettingIsOffByDefaultAndNamedVoiceID() {
        #expect(VoiceIDSetting.id == "voiceid.enabled")
        #expect(VoiceIDSetting.defaultValue == false)
    }
}
