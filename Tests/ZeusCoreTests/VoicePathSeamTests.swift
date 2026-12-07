import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice path seams")
struct VoicePathSeamTests {
    private let turn = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let other = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    @Test func blankScalarsStayTheFiveDocumentedMembers() {
        #expect(VoicePathSeam.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(!VoicePathSeam.blankScalars.contains("\u{200B}"))
        #expect(!VoicePathSeam.blankScalars.contains("\u{000B}"))
        #expect(!VoicePathSeam.blankScalars.contains("\u{3000}"))
    }

    @Test func asrKeepsTheHeardGenerationAndDropsAReplacement() {
        #expect(VoicePathSeam.admitASR(transcript: " open the calculator ", ownedGeneration: 4, activeGeneration: 4, cancelled: false) == .proceed("open the calculator"))
        #expect(VoicePathSeam.admitASR(transcript: "open the calculator", ownedGeneration: 4, activeGeneration: 5, cancelled: false) == .drop(.superseded))
        #expect(VoicePathSeam.admitASR(transcript: "open the calculator", ownedGeneration: 4, activeGeneration: 4, cancelled: true) == .drop(.cancelled))
        #expect(VoicePathSeam.admitASR(transcript: " \t\n\r\u{00A0}", ownedGeneration: 4, activeGeneration: 4, cancelled: false) == .drop(.empty))
        #expect(VoicePathSeam.admitASR(transcript: "", ownedGeneration: 4, activeGeneration: 5, cancelled: true) == .drop(.cancelled))
    }

    @Test func asrStripsControlsAndKeepsAZeroWidthSpace() {
        let zwsp = "\u{200B}"
        #expect(VoicePathSeam.admitASR(transcript: zwsp, ownedGeneration: 1, activeGeneration: 1, cancelled: false) == .proceed(zwsp))
        #expect(VoicePathSeam.admitASR(transcript: " \(zwsp) ", ownedGeneration: 1, activeGeneration: 1, cancelled: false) == .proceed(zwsp))
        #expect(VoicePathSeam.admitASR(transcript: "\u{0007}open\u{000B} it\u{007F}", ownedGeneration: 1, activeGeneration: 1, cancelled: false) == .proceed("open it"))
        #expect(VoicePathSeam.admitASR(transcript: "\u{3000}hello", ownedGeneration: 1, activeGeneration: 1, cancelled: false) == .proceed("\u{3000}hello"))
        #expect(VoicePathSeam.admitASR(transcript: "\u{00A0}hello\u{00A0}", ownedGeneration: 1, activeGeneration: 1, cancelled: false) == .proceed("hello"))
        #expect(VoicePathSeam.generationIsLive(owned: 2, active: 2, cancelled: false))
        #expect(!VoicePathSeam.generationIsLive(owned: 2, active: 3, cancelled: false))
        #expect(!VoicePathSeam.generationIsLive(owned: 2, active: 2, cancelled: true))
    }

    @Test func asrCutsARunawayTranscriptAtTheStageLimit() {
        let long = String(repeating: "a", count: VoicePathSeam.asrLimit + 25)
        let decision = VoicePathSeam.admitASR(transcript: long, ownedGeneration: 1, activeGeneration: 1, cancelled: false)
        #expect(decision == .proceed(String(repeating: "a", count: VoicePathSeam.asrLimit)))
        let scanned = String(repeating: "b", count: VoicePathSeam.scanCap + 10)
        let cut = VoicePathSeam.cleaned(scanned, limit: VoicePathSeam.asrLimit)
        #expect(cut.count == VoicePathSeam.asrLimit)
    }

    @Test func modelTextReachesSpeechOnlyForTheLiveTurn() {
        #expect(VoicePathSeam.admitModel(text: " The capital is Lisbon. ", ownedTurn: turn, activeTurn: turn, cancelled: false) == .proceed("The capital is Lisbon."))
        #expect(VoicePathSeam.admitModel(text: "The capital is Lisbon.", ownedTurn: turn, activeTurn: other, cancelled: false) == .drop(.superseded))
        #expect(VoicePathSeam.admitModel(text: "The capital is Lisbon.", ownedTurn: turn, activeTurn: nil, cancelled: false) == .proceed("The capital is Lisbon."))
        #expect(VoicePathSeam.admitModel(text: "The capital is Lisbon.", ownedTurn: turn, activeTurn: turn, cancelled: true) == .drop(.cancelled))
        #expect(VoicePathSeam.admitModel(text: "\u{0007}", ownedTurn: turn, activeTurn: turn, cancelled: false) == .drop(.empty))
        #expect(VoicePathSeam.turnIsLive(ownedTurn: turn, activeTurn: turn, cancelled: false))
        #expect(VoicePathSeam.turnIsLive(ownedTurn: turn, activeTurn: nil, cancelled: false))
        #expect(!VoicePathSeam.turnIsLive(ownedTurn: turn, activeTurn: other, cancelled: false))
        #expect(!VoicePathSeam.turnIsLive(ownedTurn: turn, activeTurn: turn, cancelled: true))
    }

    @Test func ttsQueuesOnlyTheCurrentEpochAndRefusesALateCommit() {
        #expect(VoicePathSeam.admitTTS(text: " Ready. ", ownedEpoch: 3, activeEpoch: 3, cancelled: false) == .proceed("Ready."))
        #expect(VoicePathSeam.admitTTS(text: "Ready.", ownedEpoch: 3, activeEpoch: 4, cancelled: false) == .drop(.superseded))
        #expect(VoicePathSeam.admitTTS(text: "Ready.", ownedEpoch: 3, activeEpoch: 3, cancelled: true) == .drop(.cancelled))
        #expect(VoicePathSeam.admitTTS(text: " \n", ownedEpoch: 0, activeEpoch: 0, cancelled: false) == .drop(.empty))
        #expect(VoicePathSeam.ttsMayCommit(ownedEpoch: 3, activeEpoch: 3, cancelled: false))
        #expect(!VoicePathSeam.ttsMayCommit(ownedEpoch: 3, activeEpoch: 4, cancelled: false))
        #expect(!VoicePathSeam.ttsMayCommit(ownedEpoch: 3, activeEpoch: 3, cancelled: true))
    }

    @Test func aStopAndItsFlushStayOnTheSessionThatClaimedThem() {
        #expect(VoicePathSeam.mayStopCapture(ownedSession: 7, activeSession: 7))
        #expect(!VoicePathSeam.mayStopCapture(ownedSession: 7, activeSession: 8))
        #expect(VoicePathSeam.mayFlushSTT(ownedGeneration: 7, activeGeneration: 7, alreadyFlushed: false))
        #expect(!VoicePathSeam.mayFlushSTT(ownedGeneration: 7, activeGeneration: 8, alreadyFlushed: false))
        #expect(!VoicePathSeam.mayFlushSTT(ownedGeneration: 7, activeGeneration: 7, alreadyFlushed: true))
        #expect(!VoicePathSeam.mayFlushSTT(ownedGeneration: 0, activeGeneration: 0, alreadyFlushed: false))
    }

    @Test func appleRecoveryInstallsOnlyTheCurrentAttempt() {
        #expect(AppleASRRecovery.mayReopen(appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: false))
        #expect(!AppleASRRecovery.mayReopen(appleRecognition: false, ownedSession: 4, activeSession: 4, stopping: false))
        #expect(!AppleASRRecovery.mayReopen(appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: true))
        #expect(!AppleASRRecovery.mayReopen(appleRecognition: true, ownedSession: 4, activeSession: 5, stopping: false))
        #expect(AppleASRRecovery.mayInstall(
            appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: false,
            ownedAttempt: 2, activeAttempt: 2))
        #expect(!AppleASRRecovery.mayInstall(
            appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: false,
            ownedAttempt: 2, activeAttempt: 3))
        #expect(!AppleASRRecovery.mayInstall(
            appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: true,
            ownedAttempt: 2, activeAttempt: 2))
        #expect(!AppleASRRecovery.mayInstall(
            appleRecognition: false, ownedSession: 4, activeSession: 4, stopping: false,
            ownedAttempt: 1, activeAttempt: 1))
        #expect(!AppleASRRecovery.mayInstall(
            appleRecognition: true, ownedSession: 4, activeSession: 4, stopping: false,
            ownedAttempt: 0, activeAttempt: 0))
    }

    @Test func cleanedIsIdempotentBoundedControlFreeAndPreservesNonBlankUnicode() {
        let alphabet: [Unicode.Scalar] = [
            "a", "Z", "0", " ", "\t", "\n", "\r", "\u{00A0}",
            "\u{200B}", "\u{3000}", "\u{0000}", "\u{0007}", "\u{000B}", "\u{001F}", "\u{007F}",
            "\u{00E9}", "\u{0301}", "\u{1F680}",
        ]
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func nextInt(_ upper: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(upper))
        }

        var samples: [String] = [
            "",
            " ",
            "a   b",
            " \t\n\r\u{00A0}a   b\u{00A0}",
            "abc   def",
            "\u{200B}   \u{200B}",
            "\u{3000}   \u{3000}",
            "\u{0000}\u{0007}hi\u{007F}   there",
        ]
        for _ in 0..<240 {
            let count = nextInt(28)
            var scalars = String.UnicodeScalarView()
            for _ in 0..<count { scalars.append(alphabet[nextInt(alphabet.count)]) }
            samples.append(String(scalars))
        }

        let limits = [-1, 0, 1, 2, 3, 4, 8, 16, 64]
        for raw in samples {
            for limit in limits {
                let once = VoicePathSeam.cleaned(raw, limit: limit)
                let twice = VoicePathSeam.cleaned(once, limit: limit)
                #expect(once == twice, "cleaned must be idempotent for limit=\(limit), raw=\(raw.debugDescription)")
                let scalars = Array(once.unicodeScalars)
                #expect(scalars.count <= max(0, limit))
                if let first = scalars.first, let last = scalars.last {
                    #expect(!VoicePathSeam.blankScalars.contains(first), "leading blank remained in \(once.debugDescription)")
                    #expect(!VoicePathSeam.blankScalars.contains(last), "trailing blank remained in \(once.debugDescription)")
                }
                for scalar in scalars {
                    let isControl = scalar.value < 0x20 || scalar.value == 0x7F
                    #expect(!isControl || VoicePathSeam.blankScalars.contains(scalar), "control scalar U+\(String(scalar.value, radix: 16)) leaked")
                }
            }
        }
        // Regression check for truncation landing inside whitespace: "a   b" cut to 2 must trim trailing space.
        #expect(VoicePathSeam.cleaned("a   b", limit: 2) == "a")
        #expect(VoicePathSeam.cleaned("a\u{00A0}\u{00A0}b", limit: 3) == "a")
    }
}
