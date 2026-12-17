import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Voice ID in the app: the on-device vault (mode 0600, forget), the gate the wake word calls, the verdict a
/// spoken approval needs, and the enrolment flow. A fake embedder and a fake recorder stand in for the Core ML
/// model and the microphone: no model is downloaded, no microphone is opened, no audio is captured.
@MainActor
@Suite("Voice ID gate", .serialized)
struct VoiceIDGateTests {
    // MARK: Fakes

    final class FakeEmbedder: VoiceEmbedder, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        let answer: @Sendable (Int) throws -> [Float]?
        init(_ answer: @escaping @Sendable () throws -> [Float]?) { self.answer = { _ in try answer() } }
        init(indexed answer: @escaping @Sendable (Int) throws -> [Float]?) { self.answer = answer }
        var calls: Int { lock.withLock { count } }
        func embedding(samples: [Float]) throws -> [Float]? {
            let index = lock.withLock { () -> Int in count += 1; return count }
            return try answer(index)
        }
    }

    final class FakeRecorder: VoiceClipRecorder {
        var opened = 0
        var clips: [[Float]] = []
        var failToStart = false
        func start() throws {
            opened += 1
            if failToStart { throw VoiceIDTests.EmbedderFailure() }
        }
        func stop() -> [Float] { clips.isEmpty ? [] : clips.removeFirst() }
    }

    struct Fixture {
        let directory: URL
        let vault: VoicePrintVault
        init() {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("voice-id-\(UUID().uuidString)", isDirectory: true)
            vault = VoicePrintVault(directory: directory)
        }
        func cleanUp() { try? FileManager.default.removeItem(at: directory) }
    }

    static let owner = VoicePrint(embedding: VoiceIDTests.axis(0))!

    static func gate(_ fixture: Fixture, enabled: Bool = true, enrolled: Bool = true,
                     embedder: (any VoiceEmbedder)?) -> VoiceIDGate {
        if enrolled { _ = fixture.vault.save(owner) }
        return VoiceIDGate(vault: fixture.vault, isEnabled: { enabled }, embedder: { embedder })
    }

    static let speech = VoiceIDTests.tone(2)

    // MARK: Vault

    @Test func aSavedPrintComesBackAndTheFileIsPrivate() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.load() == .empty)
        #expect(fixture.vault.save(Self.owner))
        #expect(fixture.vault.load() == .print(Self.owner))
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.vault.url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let folder = try FileManager.default.attributesOfItem(atPath: fixture.directory.path)
        #expect((folder[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    }

    @Test func aSecondSaveKeepsTheFilePrivateAndLeavesNoTempFile() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        let other = try #require(VoicePrint(embedding: VoiceIDTests.axis(3)))
        #expect(fixture.vault.save(other))
        #expect(fixture.vault.load() == .print(other))
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.vault.url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let names = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
        #expect(names == [VoicePrintVault.fileName])
    }

    @Test func forgetWipesTheVaultAndTheFileIsGone() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        #expect(fixture.vault.forget())
        #expect(!FileManager.default.fileExists(atPath: fixture.vault.url.path))
        #expect(fixture.vault.load() == .empty)
        // Forgetting nothing is fine and reports that nothing remains.
        #expect(fixture.vault.forget())
    }

    @Test func aDamagedFileIsUnreadableAndForgetStillClearsIt() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: fixture.vault.url)
        #expect(fixture.vault.load() == .unreadable)
        #expect(fixture.vault.forget())
        #expect(fixture.vault.load() == .empty)
    }

    @Test func aFileOfTheWrongSizeIsUnreadableNotAPrint() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try Data(#"{"vector":[1,0,0]}"#.utf8).write(to: fixture.vault.url)
        #expect(fixture.vault.load() == .unreadable)
    }

    @Test func theFileNeverCarriesAudio() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        let bytes = try Data(contentsOf: fixture.vault.url)
        #expect(bytes.count < 16_000)
        let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(object.keys) == ["vector"])
    }

    // MARK: Wake fails open

    @Test func aBrokenEmbedderNeverBlocksTheWakeWord() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { throw VoiceIDTests.EmbedderFailure() }
        let gate = Self.gate(fixture, embedder: embedder)
        #expect(gate.isActive)
        #expect(await gate.admitsWake(audio: Self.speech))
        #expect(embedder.calls == 1)
    }

    @Test func aModelThatIsNotOnDiskNeverBlocksTheWakeWord() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: nil)
        #expect(await gate.admitsWake(audio: Self.speech))
    }

    @Test func noAudioOrTooLittleSpeechNeverBlocksTheWakeWord() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { VoiceIDTests.embedding(cosine: 0) }
        let gate = Self.gate(fixture, embedder: embedder)
        #expect(await gate.admitsWake(audio: nil))
        #expect(await gate.admitsWake(audio: VoiceIDTests.tone(0.3)))
        #expect(await gate.admitsWake(audio: VoiceIDTests.silence(2)))
        #expect(embedder.calls == 0)
    }

    @Test func anEnrolledOwnerWakesAndAnotherVoiceDoesNot() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let ownerGate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.6) })
        #expect(await ownerGate.admitsWake(audio: Self.speech))
        let strangerGate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.05) })
        let heard = await strangerGate.admitsWake(audio: Self.speech)
        #expect(!heard)
    }

    @Test func aRejectedWakeCallsTheRejectedClosureAndNotProceed() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.05) })
        var proceeded = 0, rejected = 0
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            gate.filterWake(audio: Self.speech, proceed: { proceeded += 1; done.resume() }, rejected: { rejected += 1; done.resume() })
        }
        #expect(proceeded == 0)
        #expect(rejected == 1)
    }

    @Test func aBrokenEmbedderThroughTheHookStillProceeds() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { throw VoiceIDTests.EmbedderFailure() })
        var proceeded = 0, rejected = 0
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            gate.filterWake(audio: Self.speech, proceed: { proceeded += 1; done.resume() }, rejected: { rejected += 1; done.resume() })
        }
        #expect(proceeded == 1)
        #expect(rejected == 0)
    }

    // MARK: Off changes nothing

    @Test func withTheSwitchOffTheWakeWordProceedsAtOnceAndTheModelIsNeverAsked() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { VoiceIDTests.embedding(cosine: 0) }
        let gate = Self.gate(fixture, enabled: false, embedder: embedder)
        #expect(!gate.isActive)
        var proceeded = 0, rejected = 0
        gate.filterWake(audio: Self.speech, proceed: { proceeded += 1 }, rejected: { rejected += 1 })
        // Synchronously: no hop, so wake timing is what it was before Voice ID existed.
        #expect(proceeded == 1)
        #expect(rejected == 0)
        #expect(embedder.calls == 0)
    }

    @Test func withNoPrintEnrolledTheWakeWordProceedsAtOnce() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, enrolled: false, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0) })
        #expect(!gate.isActive)
        var proceeded = 0
        gate.filterWake(audio: Self.speech, proceed: { proceeded += 1 }, rejected: {})
        #expect(proceeded == 1)
    }

    @Test func withTheSwitchOffAnApprovalIsDecidedExactlyAsBefore() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, enabled: false, embedder: nil)
        let voice = gate.approvalVoice(judged: nil)
        #expect(voice == nil)
        #expect(SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "b", voice: voice))
    }

    @Test func theAudioTapCollectsNothingWhileVoiceIDIsOff() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, enabled: false, embedder: nil)
        gate.refresh()
        #expect(!VoiceIDAudioTap.isCollecting)
        let tap = VoiceIDAudioTap()
        tap.append(samples: Self.speech)
        #expect(tap.snapshot() == nil)
    }

    @Test func theAudioTapKeepsOnlyTheLastSecondsWhileVoiceIDIsOn() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: nil)
        gate.refresh()
        #expect(VoiceIDAudioTap.isCollecting)
        let tap = VoiceIDAudioTap()
        tap.append(samples: VoiceIDTests.tone(10))
        #expect(tap.snapshot()?.count == VoiceIDAudioTap.maxSamples)
        gate.forget()
        #expect(!VoiceIDAudioTap.isCollecting)
        #expect(tap.snapshot() == nil)
    }

    // MARK: Approval fails closed

    @Test func anActiveGateTurnsMissingAudioIntoUnjudgedNotIntoAPass() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 1) })
        let voice = gate.approvalVoice(judged: nil)
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    @Test func aMismatchedYesKeepsTheCardAndAMatchedYesResolvesIt() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let stranger = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.05) })
        let mismatch = stranger.approvalVoice(judged: await stranger.verdict(forAudio: Self.speech))
        #expect(mismatch == .mismatch)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: mismatch))
        let owner = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.7) })
        let match = owner.approvalVoice(judged: await owner.verdict(forAudio: Self.speech))
        #expect(match == .match)
        #expect(SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: match))
    }

    @Test func aShortYesIsUnjudgedSoTheCardStays() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 1) })
        let voice = gate.approvalVoice(judged: await gate.verdict(forAudio: VoiceIDTests.tone(0.4)))
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    @Test func aBrokenEmbedderLeavesAnApprovalUnjudgedSoTheCardStays() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { throw VoiceIDTests.EmbedderFailure() })
        let voice = gate.approvalVoice(judged: await gate.verdict(forAudio: Self.speech))
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    @Test func theWakeVerdictCarriesToTheSameBreathApprovalOnceAndThenExpires() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.7) })
        #expect(await gate.admitsWake(audio: Self.speech))
        #expect(gate.consumeWakeVerdict() == .match)
        #expect(gate.consumeWakeVerdict() == nil)
    }

    // MARK: Forget

    @Test func forgetWipesTheGateTheVaultAndTheCachedModel() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTests.embedding(cosine: 0.7) })
        #expect(gate.isActive)
        #expect(gate.forget())
        #expect(!gate.isActive)
        #expect(gate.voicePrint == nil)
        #expect(!FileManager.default.fileExists(atPath: fixture.vault.url.path))
        #expect(await gate.admitsWake(audio: Self.speech))
    }

    // MARK: Enrolment

    @Test func startingTheAppOrTheGateNeverOpensTheMicrophoneOrTheModelDownload() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        var downloads = 0
        let gate = Self.gate(fixture, embedder: nil)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { nil }, ensureModel: { downloads += 1 })
        gate.refresh()
        #expect(recorder.opened == 0)
        #expect(downloads == 0)
        #expect(controller.phase == .idle)
    }

    @Test func enrolmentAsksForTheModelOnlyWhenTheUserStartsIt() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        var downloads = 0
        let embedder = FakeEmbedder { VoiceIDTests.scattered(seed: 5) }
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: { downloads += 1 })
        await controller.start()
        #expect(downloads == 1)
        #expect(recorder.opened == 0)
        #expect(controller.phase == .reading(index: 0, of: 3, line: VoiceEnrollmentPlan.lines[0]))
    }

    @Test func aFailedModelDownloadEndsEnrolmentWithAMessageAndNoMicrophone() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        let gate = Self.gate(fixture, enrolled: false, embedder: nil)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { nil },
                                                   ensureModel: { throw VoiceIDTests.EmbedderFailure() })
        await controller.start()
        if case .failed = controller.phase {} else { Issue.record("expected a failure, got \(controller.phase)") }
        #expect(recorder.opened == 0)
        #expect(!gate.isActive)
    }

    @Test func threeGoodClipsSaveAPrintAndTurnVoiceIDOnForThisMac() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTests.tone(2), VoiceIDTests.tone(2.5), VoiceIDTests.tone(3)]
        let embedder = FakeEmbedder(indexed: { VoiceIDTests.scattered(seed: $0) })
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        for _ in 0..<3 {
            await controller.startClip()
            await controller.finishClip()
        }
        #expect(controller.phase == .done)
        #expect(recorder.opened == 3)
        #expect(fixture.vault.load() != .empty)
        #expect(gate.voicePrint != nil)
        let attributes = try? FileManager.default.attributesOfItem(atPath: fixture.vault.url.path)
        #expect((attributes?[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func aTooShortClipIsAskedAgainAndNothingIsSaved() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTests.tone(0.3)]
        let embedder = FakeEmbedder { VoiceIDTests.scattered(seed: 1) }
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        await controller.startClip()
        await controller.finishClip()
        #expect(controller.phase == .reading(index: 0, of: 3, line: VoiceEnrollmentPlan.lines[0]))
        #expect(controller.hint != nil)
        #expect(fixture.vault.load() == .empty)
    }

    @Test func aMicrophoneThatWillNotStartIsReportedAndSavesNothing() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.failToStart = true
        let embedder = FakeEmbedder { VoiceIDTests.scattered(seed: 1) }
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        await controller.startClip()
        #expect(controller.hint != nil)
        #expect(fixture.vault.load() == .empty)
    }

    @Test func cancellingEnrolmentKeepsTheOldPrint() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        let embedder = FakeEmbedder { VoiceIDTests.scattered(seed: 1) }
        let gate = Self.gate(fixture, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        controller.cancel()
        #expect(controller.phase == .idle)
        #expect(fixture.vault.load() == .print(Self.owner))
    }

    // MARK: Card

    @Test func theCardIsOffByDefaultAndShowsNotEnrolled() {
        let off = VoiceIDCardModel.make(isOn: false, enrolled: false, phase: .idle, modelReady: false)
        #expect(off.statusWord == "Off")
        #expect(off.enrollTitle == "Enroll")
        #expect(!off.canForget)
        let fresh = VoiceIDCardModel.make(isOn: true, enrolled: false, phase: .idle, modelReady: true)
        #expect(fresh.statusWord == "Not enrolled")
        let ready = VoiceIDCardModel.make(isOn: true, enrolled: true, phase: .idle, modelReady: true)
        #expect(ready.statusWord == "Only your voice")
        #expect(ready.enrollTitle == "Enroll again")
        #expect(ready.canForget)
    }

    @Test func theCardAlwaysSaysVoiceIDIsAFilterAndNotALock() {
        let card = VoiceIDCardModel.make(isOn: true, enrolled: true, phase: .idle, modelReady: true)
        #expect(card.explanation.contains("not a lock"))
        #expect(!card.explanation.contains("\u{2014}"))
    }
}
