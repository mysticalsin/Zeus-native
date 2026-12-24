import AVFoundation
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The live chain in AVAudioEngine's offline mode: no device, nothing is played, no preferences are read.
@MainActor
@Suite("Ultron audio chain", .serialized)
struct UltronAudioChainTests {
    /// The settings the chain under test reads, and everything it handed to its player.
    @MainActor final class Rig {
        var percent = 75.0
        private(set) var queued: [[Float]] = []
        private(set) var chain: UltronAudioChain!
        var samples: [Float] { queued.flatMap { $0 } }

        init() {
            chain = UltronAudioChain(parameters: { [unowned self] in .make(percent: percent) }, offline: true)
            chain.onQueued = { [unowned self] in queued.append($0) }
        }

        /// Renders until nothing is left in the worker or on the player.
        func settle() async throws {
            let deadline = ContinuousClock.now + .seconds(60)
            while chain.isPlaying, ContinuousClock.now < deadline {
                chain.renderOffline()
                try await Task.sleep(for: .milliseconds(1))
            }
        }
    }

    private static let tail = 2_880

    private func voice(_ count: Int, pitch: Double = 140, offset: Int = 0) -> [Float] {
        (offset..<offset + count).map { n in
            let t = Double(n) / 24_000
            return Float(0.2 * sin(2 * .pi * pitch * t) + 0.1 * sin(2 * .pi * pitch * 5 * t))
        }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer { UltronAudioChain.buffer(from: samples)! }

    /// What one uninterrupted line should sound like.
    private func expected(_ input: [Float], percent: Double = 75) -> [Float] {
        var effect = VoiceEffectProcessor(spec: VoiceEffectPresets.ultron(.make(percent: percent)), sampleRate: 24_000)
        var out = effect.process(input)
        out += effect.finish(tailSeconds: 0.12)
        return out
    }

    @Test func orderIsKeptAcrossBuffersAndTheEndOfTheLine() async throws {
        let rig = Rig()
        let parts = [voice(9_000), voice(100, offset: 9_000), voice(20_000, offset: 9_100)]
        for part in parts { #expect(rig.chain.schedule(buffer(part))) }
        rig.chain.endLine()
        try await rig.settle()
        #expect(rig.samples == expected(parts.flatMap { $0 }))
    }

    @Test(arguments: [true, false])
    func nothingFromAStoppedLinePlaysAfterABargeIn(hardStop: Bool) async throws {
        let rig = Rig()
        rig.chain.schedule(buffer(voice(48_000, pitch: 300)))
        rig.chain.endLine()
        if hardStop { rig.chain.stop() } else { rig.chain.abandonLine() }
        let before = rig.samples.count
        let next = voice(12_000)
        rig.chain.schedule(buffer(next))
        rig.chain.endLine()
        try await rig.settle()
        #expect(Array(rig.samples.dropFirst(before)) == expected(next))
    }

    @Test func drainedWaitsForWhatIsStillInTheWorker() async throws {
        let rig = Rig()
        let input = voice(48_000)
        rig.chain.schedule(buffer(input))
        rig.chain.endLine()
        #expect(rig.samples.isEmpty, "the effect does not run on the caller")
        #expect(rig.chain.isPlaying, "audio inside the worker still counts")
        let driver = Task { @MainActor in
            while !Task.isCancelled {
                rig.chain.renderOffline()
                try? await Task.sleep(for: .milliseconds(1))
            }
        }
        await rig.chain.drained()
        driver.cancel()
        #expect(rig.samples.count == input.count + Self.tail)
    }

    @Test func theNeutralPathIsSynchronousAndBitExact() {
        let rig = Rig()
        rig.percent = 0
        let input = voice(48_000)
        #expect(rig.chain.schedule(buffer(input)))
        #expect(rig.samples.map(\.bitPattern) == input.map(\.bitPattern))
        rig.chain.endLine()
        #expect(rig.queued.count == 1)
    }

    @Test func theFirstAudioOfALongBufferIsQueuedBeforeTheRestIsProcessed() async throws {
        let rig = Rig()
        let input = voice(240_000)
        rig.chain.schedule(buffer(input))
        rig.chain.endLine()
        try await rig.settle()
        let first = try #require(rig.queued.first)
        #expect(first.count <= 6_000, "first piece is \(first.count) frames")
        #expect(rig.queued.count > 30)
        #expect(rig.samples.count == input.count + Self.tail)
    }

    @Test func aSettingChangedMidLineAppliesFromTheNextLine() async throws {
        let rig = Rig()
        let first = voice(9_000), second = voice(9_000, offset: 9_000)
        rig.chain.schedule(buffer(first))
        rig.percent = 0
        rig.chain.schedule(buffer(second))
        rig.chain.endLine()
        let next = voice(2_400)
        rig.chain.schedule(buffer(next))
        rig.chain.endLine()
        try await rig.settle()
        #expect(rig.samples == expected(first + second) + next)
    }

    @Test func aFileLineEndsItselfOnce() async throws {
        let rig = Rig()
        let input = voice(12_000)
        var pcm = Data()
        for sample in input { withUnsafeBytes(of: Int16(sample * 32_767).littleEndian) { pcm.append(contentsOf: $0) } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-chain-\(UUID().uuidString).pcm")
        try pcm.write(to: url)
        #expect(rig.chain.scheduleFile(url))
        #expect(!rig.chain.lineIsOpen)
        rig.chain.endLine()
        try await rig.settle()
        #expect(rig.samples.count == input.count + Self.tail)
    }

    private func pcmBytes(_ count: Int) -> Data {
        var pcm = Data()
        for sample in voice(count) { withUnsafeBytes(of: Int16(sample * 32_767).littleEndian) { pcm.append(contentsOf: $0) } }
        return pcm
    }

    @Test func aStreamedLineEndsOnceWhetherItFinishesOrFails() async throws {
        for fails in [false, true] {
            let rig = Rig()
            let feeder = PCMStreamFeeder(chain: rig.chain) {}
            feeder.push(pcmBytes(12_000))
            #expect(rig.chain.lineIsOpen)
            if fails { feeder.discard() } else { feeder.finish() }
            #expect(!rig.chain.lineIsOpen)
            feeder.discard()
            try await rig.settle()
            // A failed stream plays what arrived; the 10 ms held back for the fade is dropped with it.
            #expect(rig.samples.count == (fails ? 12_000 - 240 : 12_000) + Self.tail)
        }
    }

    @Test func anOldStreamCannotEndANewerLine() async throws {
        let rig = Rig()
        let old = PCMStreamFeeder(chain: rig.chain) {}
        old.push(pcmBytes(12_000))
        rig.chain.stop()
        rig.chain.schedule(buffer(voice(6_000)))
        old.discard()
        #expect(rig.chain.lineIsOpen)
    }

    @Test func pauseHoldsWhileLaterPiecesArrive() async throws {
        let rig = Rig()
        rig.chain.schedule(buffer(voice(48_000)))
        rig.chain.pausePlayback()
        let deadline = ContinuousClock.now + .seconds(60)
        while rig.samples.count < 40_000, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!rig.chain.isPlayerRunning)
        rig.chain.resumePlayback()
        #expect(rig.chain.isPlayerRunning)
        rig.chain.stop()
    }

    /// Prints what a second of audio costs the main actor, so before and after can be compared.
    @Test func schedulingCostsTheMainActorLittle() async throws {
        let rig = Rig()
        rig.chain.schedule(buffer(voice(240_000)))
        rig.chain.endLine()
        try await rig.settle()
        let perSecond = rig.chain.mainThreadSeconds * 1_000 / 10
        print("MAIN ms per second of audio: \(perSecond)")
        #expect(perSecond < 25)
    }
}
