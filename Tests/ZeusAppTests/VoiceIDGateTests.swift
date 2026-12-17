import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Generated audio and vectors for the Voice ID app tests. Synthetic only: tones, silence and hand-built vectors.
enum VoiceIDTestAudio {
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

    static func scattered(seed: Int, scale: Float = 3) -> [Float] {
        var state = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407
        return (0..<VoicePrint.dimension).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (Float(state >> 40) / Float(1 << 24) - 0.5) * scale
        }
    }

    /// One voice: the same direction plus reproducible noise, so an enrolment's clips agree with each other.
    static func sameVoice(seed: Int) -> [Float] {
        let noise = scattered(seed: seed)
        let length = noise.reduce(0) { $0 + $1 * $1 }.squareRoot()
        var vector = noise.map { $0 / length * 0.3 }
        vector[0] += 1
        return vector
    }

    struct EmbedderFailure: Error {}

    /// A value a test can change while a `@Sendable` closure reads it.
    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Bool
        init(_ value: Bool) { stored = value }
        var value: Bool { get { lock.withLock { stored } } set { lock.withLock { stored = newValue } } }
    }
}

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
            if failToStart { throw VoiceIDTestAudio.EmbedderFailure() }
        }
        func stop() -> [Float] { clips.isEmpty ? [] : clips.removeFirst() }
    }

    struct Fixture {
        let directory: URL
        let backend: MemoryKeychain
        let keychain: KeychainStore
        let vault: VoicePrintVault
        init() {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("voice-id-\(UUID().uuidString)", isDirectory: true)
            backend = MemoryKeychain()
            keychain = KeychainStore(backend: backend, defaults: UserDefaults(suiteName: NSTemporaryDirectory() + "zeus.voiceid.tests.\(UUID().uuidString)")!)
            vault = VoicePrintVault(directory: directory, keychain: keychain)
        }
        var keyItem: String? { backend.items["\(KeychainStore.service)|\(VoicePrintVault.keyAccount)"] }
        func cleanUp() { try? FileManager.default.removeItem(at: directory) }
    }

    static let owner = VoicePrint(embedding: VoiceIDTestAudio.axis(0))!

    /// A gate with its own collecting state (never the app's), a stored print, and a clock and deadline the test sets.
    static func gate(_ fixture: Fixture, enabled: Bool = true, enrolled: Bool = true,
                     embedder: (any VoiceEmbedder)?, now: @escaping @Sendable () -> Date = { Date() },
                     wakeDeadline: Duration = .seconds(5), approvalDeadline: Duration = .seconds(5)) -> VoiceIDGate {
        if enrolled { _ = fixture.vault.save(owner) }
        return VoiceIDGate(vault: fixture.vault, isEnabled: { enabled }, embedder: { embedder },
                           collecting: VoiceIDCollecting(switchIsOn: { enabled }), now: now, wakeDeadline: wakeDeadline,
                           approvalDeadline: approvalDeadline)
    }

    static let speech = VoiceIDTestAudio.tone(2)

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
        let other = try #require(VoicePrint(embedding: VoiceIDTestAudio.axis(3)))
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

    @Test func theFileIsSealedNotPlainJSONAndNeverCarriesAudio() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        let bytes = try Data(contentsOf: fixture.vault.url)
        #expect(bytes.count < 16_000)
        #expect((try? JSONSerialization.jsonObject(with: bytes)) == nil)
        #expect(String(decoding: bytes, as: UTF8.self).contains("vector") == false)
        // The key lives in the Keychain, 32 bytes, and never in the file.
        let key = try #require(fixture.keyItem.flatMap { Data(base64Encoded: $0) })
        #expect(key.count == 32)
        #expect(bytes.range(of: key) == nil)
    }

    @Test func aTamperedFileIsRejectedAndReadsAsNotEnrolled() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 1) })
        #expect(gate.isActive)
        var bytes = try Data(contentsOf: fixture.vault.url)
        bytes[bytes.count / 2] ^= 0xff
        try bytes.write(to: fixture.vault.url)
        #expect(fixture.vault.load() == .unreadable)
        gate.refresh()
        #expect(gate.voicePrint == nil)
        #expect(!gate.isActive)
        #expect(gate.vaultUnreadable)
    }

    @Test func aFileWithoutItsKeyOrWithAnotherKeyIsUnreadable() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        let account = VoicePrintVault.keyAccount
        let original = try #require(fixture.keychain.get(account))
        _ = fixture.keychain.remove(account)
        #expect(fixture.vault.load() == .unreadable)
        _ = fixture.keychain.set(Data(repeating: 7, count: 32).base64EncodedString(), for: account)
        #expect(fixture.vault.load() == .unreadable)
        _ = fixture.keychain.set(original, for: account)
        #expect(fixture.vault.load() == .print(Self.owner))
    }

    @Test func aPlainJSONFileFromAnEarlierBuildIsUnreadableAndASaveReplacesIt() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(Self.owner).write(to: fixture.vault.url)
        #expect(fixture.vault.load() == .unreadable)
        #expect(fixture.vault.save(Self.owner))
        #expect(fixture.vault.load() == .print(Self.owner))
    }

    @Test func theFileIsExcludedFromBackupsAndForgetRemovesTheKeyToo() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        #expect(fixture.vault.save(Self.owner))
        let values = try fixture.vault.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
        #expect(fixture.keyItem != nil)
        #expect(fixture.vault.forget())
        #expect(fixture.keyItem == nil)
    }

    @Test func aThresholdSurvivesTheSealedFile() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let tuned = try #require(VoicePrint(embedding: VoiceIDTestAudio.axis(0), threshold: 0.42))
        #expect(fixture.vault.save(tuned))
        #expect(fixture.vault.load() == .print(tuned))
    }

    // MARK: Wake fails open

    @Test func aBrokenEmbedderNeverBlocksTheWakeWord() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { throw VoiceIDTestAudio.EmbedderFailure() }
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
        let embedder = FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0) }
        let gate = Self.gate(fixture, embedder: embedder)
        #expect(await gate.admitsWake(audio: nil))
        #expect(await gate.admitsWake(audio: VoiceIDTestAudio.tone(0.3)))
        #expect(await gate.admitsWake(audio: VoiceIDTestAudio.silence(2)))
        #expect(embedder.calls == 0)
    }

    @Test func anEnrolledOwnerWakesAndAnotherVoiceDoesNot() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let ownerGate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.6) })
        #expect(await ownerGate.admitsWake(audio: Self.speech))
        let strangerGate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.05) })
        let heard = await strangerGate.admitsWake(audio: Self.speech)
        #expect(!heard)
    }

    @Test func aRejectedWakeCallsTheRejectedClosureAndNotProceed() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.05) })
        var proceeded = 0, rejected = 0
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            gate.filterWake(audio: Self.speech, proceed: { _ in proceeded += 1; done.resume() }, rejected: { rejected += 1; done.resume() })
        }
        #expect(proceeded == 0)
        #expect(rejected == 1)
    }

    @Test func aBrokenEmbedderThroughTheHookStillProceeds() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { throw VoiceIDTestAudio.EmbedderFailure() })
        var proceeded = 0, rejected = 0
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            gate.filterWake(audio: Self.speech, proceed: { _ in proceeded += 1; done.resume() }, rejected: { rejected += 1; done.resume() })
        }
        #expect(proceeded == 1)
        #expect(rejected == 0)
    }

    // MARK: Off changes nothing

    @Test func withTheSwitchOffTheWakeWordProceedsAtOnceAndTheModelIsNeverAsked() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0) }
        let gate = Self.gate(fixture, enabled: false, embedder: embedder)
        #expect(!gate.isActive)
        var proceeded = 0, rejected = 0
        gate.filterWake(audio: Self.speech, proceed: { _ in proceeded += 1 }, rejected: { rejected += 1 })
        // Synchronously: no hop, so wake timing is what it was before Voice ID existed.
        #expect(proceeded == 1)
        #expect(rejected == 0)
        #expect(embedder.calls == 0)
    }

    @Test func withNoPrintEnrolledTheWakeWordProceedsAtOnce() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, enrolled: false, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0) })
        #expect(!gate.isActive)
        var proceeded = 0
        gate.filterWake(audio: Self.speech, proceed: { _ in proceeded += 1 }, rejected: {})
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
        #expect(!gate.collecting.isCollecting)
        let tap = VoiceIDAudioTap(collecting: gate.collecting)
        tap.append(samples: Self.speech)
        #expect(tap.snapshot() == nil)
    }

    @Test func theAudioTapKeepsOnlyTheLastSecondsWhileVoiceIDIsOn() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: nil)
        gate.refresh()
        #expect(gate.collecting.isCollecting)
        let tap = VoiceIDAudioTap(collecting: gate.collecting)
        tap.append(samples: VoiceIDTestAudio.tone(10))
        // No window was marked, so the trim keeps the voiced stretch only: never more than the buffer.
        let kept = tap.snapshot()?.count ?? 0
        #expect(kept > 0 && kept <= VoiceIDAudioTap.maxSamples)
        gate.forget()
        #expect(!gate.collecting.isCollecting)
        #expect(tap.snapshot() == nil)
    }

    // MARK: Approval fails closed

    @Test func anActiveGateTurnsMissingAudioIntoUnjudgedNotIntoAPass() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 1) })
        let voice = gate.approvalVoice(judged: nil)
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    @Test func aMismatchedYesKeepsTheCardAndAMatchedYesResolvesIt() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let stranger = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.05) })
        let mismatch = stranger.approvalVoice(judged: await stranger.verdict(forAudio: Self.speech))
        #expect(mismatch == .mismatch)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: mismatch))
        let owner = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) })
        let match = owner.approvalVoice(judged: await owner.verdict(forAudio: Self.speech))
        #expect(match == .match)
        #expect(SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: match))
    }

    @Test func aShortYesIsUnjudgedSoTheCardStays() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 1) })
        let voice = gate.approvalVoice(judged: await gate.verdict(forAudio: VoiceIDTestAudio.tone(0.4)))
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    @Test func aBrokenEmbedderLeavesAnApprovalUnjudgedSoTheCardStays() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { throw VoiceIDTestAudio.EmbedderFailure() })
        let voice = gate.approvalVoice(judged: await gate.verdict(forAudio: Self.speech))
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
    }

    /// What `proceed` handed over for one wake.
    static func wake(_ gate: VoiceIDGate, audio: [Float]?) async -> VoiceIDGate.WakeVerdict? {
        await withCheckedContinuation { (done: CheckedContinuation<VoiceIDGate.WakeVerdict?, Never>) in
            gate.filterWake(audio: audio, proceed: { done.resume(returning: $0) }, rejected: { done.resume(returning: nil) })
        }
    }

    @Test func aWakeVerdictIsAValueBoundToItsOwnWakeAndNeverAmbientState() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) })
        // Wake A is the owner's. Its verdict rides with turn A only.
        let wakeA = await Self.wake(gate, audio: Self.speech)
        #expect(gate.approvalVoice(wake: wakeA) == .match)
        // Turn B carries no verdict of its own (a bare "Hey Zeus", an injected wake, a key press): never A's match.
        let voiceB = gate.approvalVoice(wake: nil)
        #expect(voiceB == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "card", displayedCardID: "card", voice: voiceB))
        // And the verdict is the same value however many times it is read: nothing was consumed or stored.
        #expect(gate.approvalVoice(wake: wakeA) == .match)
        #expect(gate.approvalVoice(judged: nil) == .unjudged)
    }

    @Test func aWakeVerdictExpiresOnAnInjectedClock() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let clock = Clock(Date(timeIntervalSince1970: 1_000))
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) }, now: { clock.now })
        let wake = await Self.wake(gate, audio: Self.speech)
        clock.now = Date(timeIntervalSince1970: 1_000 + VoiceIDGate.wakeVerdictLifetime - 1)
        #expect(gate.approvalVoice(wake: wake) == .match)
        clock.now = Date(timeIntervalSince1970: 1_000 + VoiceIDGate.wakeVerdictLifetime + 1)
        #expect(gate.approvalVoice(wake: wake) == .unjudged)
    }

    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Date
        init(_ date: Date) { stored = date }
        var now: Date { get { lock.withLock { stored } } set { lock.withLock { stored = newValue } } }
    }

    @Test func aWakeWithTheSwitchOffCarriesNoVerdictAndTheOldRuleStands() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, enabled: false, embedder: nil)
        let wake = await Self.wake(gate, audio: Self.speech)
        #expect(wake == nil)
        #expect(gate.approvalVoice(wake: wake) == nil)
    }

    @Test func theInjectedWakeAndTheListenerBothGoThroughTheFilterAndTheListenerArmsTheGateFirst() throws {
        let source = try Self.source("Sources/Zeus/Voice/WakeWordController.swift")
        let inject = try #require(source.range(of: "func injectWakeFile"))
        let tail = try #require(source.range(of: "/// Every 10 minutes", range: inject.upperBound..<source.endIndex))
        let body = String(source[inject.lowerBound..<tail.lowerBound])
        #expect(body.contains("routeWake("))
        #expect(!body.contains("woke(request)"))
        let start = try #require(source.range(of: "private func startListener"))
        let arm = try #require(source.range(of: "VoiceIDGate.shared.arm()", range: start.upperBound..<source.endIndex))
        let begin = try #require(source.range(of: "try listener.start()", range: start.upperBound..<source.endIndex))
        #expect(arm.lowerBound < begin.lowerBound)
    }

    static func source(_ relativePath: String, file: StaticString = #filePath) throws -> String {
        var url = URL(fileURLWithPath: "\(file)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        return try String(contentsOf: url.appendingPathComponent(relativePath), encoding: .utf8)
    }

    // MARK: Arming, deadline, one model load

    @Test func armingStartsCollectingOnlyWhenVoiceIDIsOnAndAVoiceIsEnrolled() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let on = Self.gate(fixture, embedder: nil)
        on.collecting.setEnrolled(false)
        #expect(!on.collecting.isCollecting)
        on.arm()
        #expect(on.collecting.isCollecting)

        let off = Self.gate(fixture, enabled: false, enrolled: false, embedder: nil)
        off.arm()
        #expect(!off.collecting.isCollecting)
    }

    @Test func armingWithVoiceIDOffNeverAsksForTheModel() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        _ = fixture.vault.save(Self.owner)
        var loads = 0
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { false }, embedder: { loads += 1; return nil },
                               collecting: VoiceIDCollecting(switchIsOn: { false }))
        gate.arm()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(loads == 0)
    }

    @Test func theCollectingFlagReadsTheSwitchSoTurningItOffByAnyPathStopsBuffering() {
        let switchOn = VoiceIDTestAudio.Flag(true)
        let collecting = VoiceIDCollecting(switchIsOn: { switchOn.value })
        collecting.setEnrolled(true)
        let tap = VoiceIDAudioTap(collecting: collecting)
        tap.append(samples: Self.speech)
        #expect(tap.snapshot() != nil)
        switchOn.value = false
        #expect(!collecting.isCollecting)
        #expect(tap.snapshot() == nil)
        tap.append(samples: Self.speech)
        switchOn.value = true
        // What was heard while off was never copied: only the first stretch is there.
        let kept = tap.snapshot()?.count ?? 0
        #expect(kept > 0 && kept <= Self.speech.count + 2 * Int(VoiceIDTrim.padSeconds * 16_000))
    }

    @Test func theTapTrimsToTheMarkedWakeWindowPlusAPad() {
        let collecting = VoiceIDCollecting(switchIsOn: { true })
        collecting.setEnrolled(true)
        let tap = VoiceIDAudioTap(collecting: collecting)
        // Another voice, then quiet, then the wake phrase, then a long tail of silence.
        tap.append(samples: VoiceIDTestAudio.tone(1, hz: 440))
        tap.append(samples: VoiceIDTestAudio.silence(0.5))
        tap.markWindowStart(prerollSeconds: 0.3)
        tap.append(samples: VoiceIDTestAudio.silence(0.3))
        tap.append(samples: VoiceIDTestAudio.tone(1))
        tap.append(samples: VoiceIDTestAudio.silence(2))
        let kept = tap.snapshot() ?? []
        #expect(!kept.isEmpty)
        #expect(kept.count < 2 * 16_000)
        #expect(SpeechSeconds.seconds(samples: kept) > 0.9)
    }

    @Test func aSlowOrHungColdModelLoadNeverMakesZeusDeaf() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        _ = fixture.vault.save(Self.owner)
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { true },
                               embedder: { try? await Task.sleep(for: .seconds(3)); return FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.05) } },
                               collecting: VoiceIDCollecting(switchIsOn: { true }), wakeDeadline: .milliseconds(100))
        let started = ContinuousClock.now
        let wake = await Self.wake(gate, audio: Self.speech)
        let took = ContinuousClock.now - started
        #expect(took < .seconds(2))
        // Proceeded (not rejected) and unjudged: the wake word fails open at the deadline.
        #expect(wake?.verdict == .unjudged)
    }

    @Test func aSlowEmbeddingAlsoFailsOpenAtTheDeadline() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let slow = FakeEmbedder { Thread.sleep(forTimeInterval: 1); return VoiceIDTestAudio.embedding(cosine: 0.05) }
        let gate = Self.gate(fixture, embedder: slow, wakeDeadline: .milliseconds(100))
        let started = ContinuousClock.now
        let wake = await Self.wake(gate, audio: Self.speech)
        #expect(ContinuousClock.now - started < .milliseconds(900))
        #expect(wake?.verdict == .unjudged)
    }

    @Test func theModelLoadIsSharedAcrossCallersAndAfterEnrolment() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        _ = fixture.vault.save(Self.owner)
        let loads = Counter()
        let embedder = FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) }
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { true },
                               embedder: { loads.bump(); try? await Task.sleep(for: .milliseconds(100)); return embedder },
                               collecting: VoiceIDCollecting(switchIsOn: { true }))
        async let a = gate.verdict(forAudio: Self.speech)
        async let b = gate.verdict(forAudio: Self.speech)
        async let c = gate.verdict(forAudio: Self.speech)
        let all = await [a, b, c]
        #expect(all == [.match, .match, .match])
        #expect(loads.value == 1)
        _ = await gate.verdict(forAudio: Self.speech)
        #expect(loads.value == 1)
    }

    @Test func afterEnrolmentTheGateReusesTheEnrolmentsEmbedder() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let loads = Counter()
        let embedder = FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) }
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { true }, embedder: { loads.bump(); return nil },
                               collecting: VoiceIDCollecting(switchIsOn: { true }))
        #expect(gate.enrolled(Self.owner, embedder: embedder))
        #expect(await gate.verdict(forAudio: Self.speech) == .match)
        #expect(loads.value == 0)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func bump() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }

    // MARK: Switch on, vault unreadable

    @Test func anUnreadableVaultWithTheSwitchOnKeepsApprovalsOnAClickAndTheWakeOpen() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 1) })
        var bytes = try Data(contentsOf: fixture.vault.url)
        bytes[bytes.count / 2] ^= 0xff
        try bytes.write(to: fixture.vault.url)
        gate.refresh()
        #expect(!gate.isActive)
        #expect(gate.approvalInPlay)
        let voice = gate.approvalVoice(judged: nil)
        #expect(voice == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: voice))
        var proceeded = 0
        gate.filterWake(audio: Self.speech, proceed: { _ in proceeded += 1 }, rejected: {})
        #expect(proceeded == 1)
    }

    @Test func anUnreadableVaultWithTheSwitchOffChangesNothing() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: fixture.vault.url)
        let gate = Self.gate(fixture, enabled: false, enrolled: false, embedder: nil)
        #expect(gate.vaultUnreadable)
        #expect(!gate.approvalInPlay)
        #expect(gate.approvalVoice(judged: nil) == nil)
    }

    // MARK: The verdict reaches the card decision

    private func controller(_ gate: VoiceIDGate) -> VoiceTurnController {
        let made = VoiceTurnController(buddy: BuddyController(), notch: NotchController(), brain: ClaudeCLIProvider(),
                                       speaker: SilentSpeaker(), voiceID: gate)
        made.seams = .silent()
        return made
    }

    @MainActor private final class SilentSpeaker: LineSpeaking {
        var isSpeaking: Bool { false }
        var engineDescription: String { "quiet" }
        func speak(_ text: String, onStart: (@MainActor () -> Void)?) { onStart?() }
        func stop() {}
    }

    @Test func buildingATurnControllerTouchesNoRealKeychainOrSupportFolder() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: nil)
        let before = fixture.backend.reads
        let turn = controller(gate)
        #expect(turn.voiceID === gate)
        #expect(fixture.backend.reads == before)
        // The default is looked up on first use, never built with the controller.
        let source = try Self.source("Sources/Zeus/App/VoiceTurnController.swift")
        #expect(!source.contains("var voiceID: VoiceIDGate = .shared"))
        #expect(!source.contains("= .shared\n") || !source.contains("voiceID: VoiceIDGate"))
    }

    @Test func theControllerPinsTheWiringOfTheVerdict() throws {
        let source = try Self.source("Sources/Zeus/App/VoiceTurnController.swift")
        let wake = try #require(source.range(of: "func wakeTurn(request: String, voice wake"))
        let wakeEnd = try #require(source.range(of: "private func rearmWakeHandsFree", range: wake.upperBound..<source.endIndex))
        #expect(source[wake.lowerBound..<wakeEnd.lowerBound].contains("approvalVerdict(forWake: wake)"))
        let complete = try #require(source.range(of: "private func complete(transcript"))
        #expect(source[complete.lowerBound...].contains("spokenApprovalMayResolve("))
    }

    @Test func theApprovalPathAlsoFailsOpenToUnjudgedAtItsDeadline() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        _ = fixture.vault.save(Self.owner)
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { true },
                               embedder: { try? await Task.sleep(for: .seconds(3)); return FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 1) } },
                               collecting: VoiceIDCollecting(switchIsOn: { true }), approvalDeadline: .milliseconds(100))
        let started = ContinuousClock.now
        let verdict = await gate.approvalVerdict(forAudio: Self.speech)
        #expect(ContinuousClock.now - started < .seconds(2))
        #expect(verdict == .unjudged)
        #expect(!SpokenApprovalCapture.applies(capturedCardID: "a", displayedCardID: "a", voice: gate.approvalVoice(judged: verdict)))
    }

    @Test func aLegacyPlainFileIsDeletedOnLoadAndOnSave() throws {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        let legacy = fixture.directory.appendingPathComponent(VoicePrintVault.legacyFileName)
        try JSONEncoder().encode(Self.owner).write(to: legacy)
        #expect(fixture.vault.load() == .empty)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        try JSONEncoder().encode(Self.owner).write(to: legacy)
        #expect(fixture.vault.save(Self.owner))
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test func theTurnControllerPassesTheVerdictToTheCardDecision() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: nil)
        let turn = controller(gate)
        #expect(turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: .match))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: .mismatch))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: .unjudged))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: nil))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "b", judged: .match))
    }

    @Test func withVoiceIDOffTheTurnControllerDecidesAsBefore() {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let turn = controller(Self.gate(fixture, enabled: false, embedder: nil))
        #expect(turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: nil))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "b", judged: nil))
    }

    @Test func aWakeTurnCarriesItsOwnVerdictToTheCardDecision() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) })
        let turn = controller(gate)
        let wake = await Self.wake(gate, audio: Self.speech)
        #expect(turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: turn.approvalVerdict(forWake: wake)))
        #expect(!turn.spokenApprovalMayResolve(capturedCardID: "a", displayedCardID: "a", judged: turn.approvalVerdict(forWake: nil)))
    }

    // MARK: Forget

    @Test func forgetWipesTheGateTheVaultAndTheCachedModel() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let gate = Self.gate(fixture, embedder: FakeEmbedder { VoiceIDTestAudio.embedding(cosine: 0.7) })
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

    @Test func enrolmentFetchesTheModelOnlyWhenTheUserStartsItAndOnlyIfItIsMissing() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        let embedder = FakeEmbedder { VoiceIDTestAudio.scattered(seed: 5) }
        var onDisk = false
        var downloads = 0
        let gate = Self.gate(fixture, enrolled: false, embedder: nil)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { onDisk ? embedder : nil },
                                                   ensureModel: { downloads += 1; onDisk = true })
        #expect(downloads == 0)
        await controller.start()
        #expect(downloads == 1)
        #expect(recorder.opened == 0)
        #expect(controller.phase == .reading(index: 0, of: 3, line: VoiceEnrollmentPlan.lines[0]))
        // A model already on disk is not fetched again.
        controller.cancel()
        await controller.start()
        #expect(downloads == 1)
    }

    @Test func aFailedModelDownloadEndsEnrolmentWithAMessageAndNoMicrophone() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        let gate = Self.gate(fixture, enrolled: false, embedder: nil)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { nil },
                                                   ensureModel: { throw VoiceIDTestAudio.EmbedderFailure() })
        await controller.start()
        if case .failed = controller.phase {} else { Issue.record("expected a failure, got \(controller.phase)") }
        #expect(recorder.opened == 0)
        #expect(!gate.isActive)
    }

    @Test func threeGoodClipsSaveAnOwnerOnlyPrint() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTestAudio.tone(2), VoiceIDTestAudio.tone(2.5), VoiceIDTestAudio.tone(3)]
        let embedder = FakeEmbedder(indexed: { VoiceIDTestAudio.sameVoice(seed: $0) })
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        for _ in 0..<3 {
            await controller.startClip()
            await controller.finishClip()
        }
        #expect(controller.phase == .done)
        // The owner's own threshold is stored with the print, inside the calibrated range.
        let stored = gate.voicePrint?.threshold
        #expect(stored != nil && VoiceIDPolicy.thresholdRange.contains(stored ?? 0))
        #expect(recorder.opened == 3)
        #expect(fixture.vault.load() != .empty)
        #expect(gate.voicePrint != nil)
        let attributes = try? FileManager.default.attributesOfItem(atPath: fixture.vault.url.path)
        #expect((attributes?[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func clipsThatDoNotSoundLikeOneVoiceRefuseTheEnrolmentAndSaveNothing() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTestAudio.tone(2), VoiceIDTestAudio.tone(2), VoiceIDTestAudio.tone(2)]
        let embedder = FakeEmbedder(indexed: { VoiceIDTestAudio.axis($0) })
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        for _ in 0..<3 {
            await controller.startClip()
            await controller.finishClip()
        }
        if case .failed = controller.phase {} else { Issue.record("expected a refusal, got \(controller.phase)") }
        #expect(fixture.vault.load() == .empty)
        #expect(!gate.isActive)
    }

    @Test func aCancelDuringTheModelDownloadIsNotOverwrittenWhenTheDownloadFinishes() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let embedder = FakeEmbedder { VoiceIDTestAudio.scattered(seed: 5) }
        let release = VoiceIDTestAudio.Flag(false)
        var onDisk = false
        let gate = Self.gate(fixture, enrolled: false, embedder: nil)
        let controller = VoiceEnrollmentController(gate: gate, recorder: FakeRecorder(), embedder: { onDisk ? embedder : nil },
                                                   ensureModel: {
            while !release.value { try? await Task.sleep(for: .milliseconds(5)) }
            onDisk = true
        })
        let running = Task { await controller.start() }
        for _ in 0..<200 where controller.phase != .preparing { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(controller.phase == .preparing)
        controller.cancel()
        #expect(controller.phase == .idle)
        release.value = true
        await running.value
        #expect(controller.phase == .idle)
    }

    @Test func aCancelWhileJudgingAClipIsNotOverwritten() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTestAudio.tone(2)]
        let embedder = FakeEmbedder { Thread.sleep(forTimeInterval: 0.3); return VoiceIDTestAudio.sameVoice(seed: 1) }
        let gate = Self.gate(fixture, enrolled: false, embedder: embedder)
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        await controller.startClip()
        let judging = Task { await controller.finishClip() }
        for _ in 0..<200 where controller.phase != .judging { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(controller.phase == .judging)
        controller.cancel()
        await judging.value
        #expect(controller.phase == .idle)
        #expect(controller.hint == nil)
    }

    @Test func enrolmentHandsItsModelToTheGateSoTheGateNeverLoadsASecondCopy() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTestAudio.tone(2), VoiceIDTestAudio.tone(2), VoiceIDTestAudio.tone(2)]
        let embedder = FakeEmbedder(indexed: { VoiceIDTestAudio.sameVoice(seed: $0) })
        let loads = Counter()
        let gate = VoiceIDGate(vault: fixture.vault, isEnabled: { true }, embedder: { loads.bump(); return nil },
                               collecting: VoiceIDCollecting(switchIsOn: { true }))
        let controller = VoiceEnrollmentController(gate: gate, recorder: recorder, embedder: { embedder }, ensureModel: {})
        await controller.start()
        for _ in 0..<3 {
            await controller.startClip()
            await controller.finishClip()
        }
        #expect(controller.phase == .done)
        _ = await gate.verdict(forAudio: Self.speech)
        #expect(loads.value == 0)
    }

    @Test func aTooShortClipIsAskedAgainAndNothingIsSaved() async {
        let fixture = Fixture(); defer { fixture.cleanUp() }
        let recorder = FakeRecorder()
        recorder.clips = [VoiceIDTestAudio.tone(0.3)]
        let embedder = FakeEmbedder { VoiceIDTestAudio.scattered(seed: 1) }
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
        let embedder = FakeEmbedder { VoiceIDTestAudio.scattered(seed: 1) }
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
        let embedder = FakeEmbedder { VoiceIDTestAudio.scattered(seed: 1) }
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

    @Test func theCardSaysShortSpokenApprovalsNeedAClickWhileVoiceIDIsOn() {
        let card = VoiceIDCardModel.make(isOn: true, enrolled: true, phase: .idle, modelReady: true)
        #expect(card.explanation.contains("short spoken approvals need a click"))
    }

    @Test func theCardAlwaysSaysVoiceIDIsAFilterAndNotALock() {
        let card = VoiceIDCardModel.make(isOn: true, enrolled: true, phase: .idle, modelReady: true)
        #expect(card.explanation.contains("not a lock"))
        #expect(!card.explanation.contains("\u{2014}"))
    }
}
