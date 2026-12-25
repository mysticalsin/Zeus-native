import Foundation
import Testing
@testable import ZeusCore

@Suite("Polyglot segmenter and pipeline hardening")
struct PolyglotHardeningTests {
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextSignedFloat() -> Float {
            let unit = Float(next() >> 40) / Float(1 << 24)
            return unit * 2 - 1
        }
    }

    private struct StubRecognizer: PolyglotRecognizing {
        func transcribe(samples: [Float], language: String?) async throws -> String { "bonjour tout le monde" }
    }

    private struct StubDetector: PolyglotLanguageDetecting {
        func detect(_ text: String) -> (code: String, confidence: Double)? { ("fr", 0.95) }
    }

    private struct StubTranslator: PolyglotTranslating {
        func status(from source: String, to target: String) async -> PolyglotPackStatus { .installed }
        func translate(_ requests: [PolyglotTranslationRequest], from source: String, to target: String) async throws -> [String] {
            requests.map { "en:\($0.text)" }
        }
    }

    private func tone(frames: Int, frameSize: Int = 320, amplitude: Float = 0.15) -> [Float] {
        (0..<(frames * frameSize)).map { index in
            Float(sin(Double(index) * 0.23)) * amplitude
        }
    }

    @Test func segmenterRejectsBadConfigAndRecoversAfterNonFiniteAudioGlitches() {
        // Non-positive config values previously caused infinite loops (frame <= 0) or division-by-zero traps (partialEveryFrames <= 0).
        var hostile = PolyglotSegmenter.Config()
        hostile.sampleRate = 0
        hostile.frame = 0
        hostile.threshold = .nan
        hostile.startFrames = -5
        hostile.hangoverFrames = 0
        hostile.prerollFrames = -3
        hostile.minSpeechFrames = 0
        hostile.maxFrames = 0
        hostile.partialEveryFrames = 0

        var hostileSegmenter = PolyglotSegmenter(config: hostile)
        let hostileEvents = hostileSegmenter.feed([0.5, 0.5, 0.5, 0.0, 0.0])
        _ = hostileSegmenter.flush()
        #expect(!hostileEvents.isEmpty || !hostileSegmenter.isSpeaking)

        // CoreAudio NaN / +/-Infinity glitches during silence previously poisoned `floor` permanently, making the segmenter deaf.
        var segmenter = PolyglotSegmenter()
        let nanGlitch = [Float](repeating: .nan, count: 320 * 5)
        let infGlitch = [Float](repeating: .infinity, count: 320 * 5)
        let negInfGlitch = [Float](repeating: -.infinity, count: 320 * 5)
        #expect(segmenter.feed(nanGlitch).isEmpty)
        #expect(segmenter.feed(infGlitch).isEmpty)
        #expect(segmenter.feed(negInfGlitch).isEmpty)

        // Subsequent clean speech followed by silence must still be detected and finalized.
        let events = segmenter.feed(tone(frames: 25) + [Float](repeating: 0, count: 320 * 40))
        let finals = events.filter {
            if case .final = $0 { return true }
            return false
        }
        #expect(finals.count == 1)
    }

    @Test func pipelineBatchingTrackerAndRunIDsRejectOverflowAndNonFiniteInputs() async {
        // Batching with limit <= 0 previously hung forever.
        let items = [
            ("fr", PolyglotTranslationRequest(id: 1, text: "un")),
            ("fr", PolyglotTranslationRequest(id: 2, text: "deux")),
            ("es", PolyglotTranslationRequest(id: 3, text: "tres")),
        ]
        let zeroLimit = PolyglotBatching.group(items, limit: 0)
        #expect(zeroLimit.count == 3)
        let negativeLimit = PolyglotBatching.group(items, limit: -10)
        #expect(negativeLimit.count == 3)

        // Run ID calculation saturates safely instead of trapping on Int overflow.
        let saturated = PolyglotRunIDs.firstID(run: Int.max)
        #expect(saturated == Int.max)
        let nearMax = PolyglotRunIDs.firstID(run: Int.max / PolyglotRunIDs.blockSize + 5)
        #expect(nearMax == Int.max)

        // Language tracker ignores non-finite confidence and empty/whitespace codes without poisoning `current`.
        var tracker = PolyglotLanguageTracker(expected: ["fr", "en"])
        #expect(tracker.resolve((code: "fr", confidence: .nan), wordCount: 5) == nil)
        #expect(tracker.resolve((code: "fr", confidence: .infinity), wordCount: 5) == nil)
        #expect(tracker.resolve((code: "   ", confidence: 0.99), wordCount: 5) == nil)
        #expect(tracker.resolve((code: "fr-CA", confidence: 0.9), wordCount: 4) == "fr")
        #expect(tracker.resolve((code: "", confidence: 0.99), wordCount: 5) == "fr")
        #expect(tracker.resolve((code: "de", confidence: .nan), wordCount: 5) == "fr")
        #expect(tracker.current == "fr")

        // Pipeline clamps passLimit <= 0 so work() cannot spin forever.
        let pipeline = PolyglotPipeline(
            recognizer: StubRecognizer(),
            detector: StubDetector(),
            translator: StubTranslator(),
            target: "en",
            passLimit: 0,
            emit: { _ in }
        )
        let passLimit = await pipeline.passLimit
        #expect(passLimit >= 1)
    }

    @Test func polyglotFuzzAcross500SeedsNeverLoopsOrDeafens() {
        var rng = SplitMix64(state: 0x9017_6107_F022_1337)

        for seed in 0..<500 {
            var config = PolyglotSegmenter.Config()
            config.frame = Int(rng.next() % 64) - 4
            config.startFrames = Int(rng.next() % 5) - 1
            config.hangoverFrames = Int(rng.next() % 6) - 1
            config.prerollFrames = Int(rng.next() % 5) - 2
            config.minSpeechFrames = Int(rng.next() % 5) - 1
            config.maxFrames = Int(rng.next() % 12) - 1
            config.partialEveryFrames = Int(rng.next() % 5) - 1
            let thresholdRoll = rng.next() % 6
            config.threshold = switch thresholdRoll {
            case 0: .nan
            case 1: -.infinity
            case 2: 0
            default: 0.01 + Float(rng.next() % 50) * 0.002
            }

            var segmenter = PolyglotSegmenter(config: config)
            let count = 16 + Int(rng.next() % 96)
            var samples = [Float]()
            samples.reserveCapacity(count)
            for _ in 0..<count {
                switch rng.next() % 12 {
                case 0: samples.append(.nan)
                case 1: samples.append(.infinity)
                case 2: samples.append(-.infinity)
                case 3: samples.append(1e24)
                default: samples.append(rng.nextSignedFloat() * 0.25)
                }
            }
            _ = segmenter.feed(samples)
            _ = segmenter.flush()
            #expect(!segmenter.isSpeaking)

            // Tracker fuzzing across empty codes, NaN/Inf confidences, and valid codes.
            var tracker = PolyglotLanguageTracker(expected: ["en", "fr"])
            let codes = ["", " ", "en", "fr-CA", "de", "zh-Hans"]
            for _ in 0..<6 {
                let code = codes[Int(rng.next() % UInt64(codes.count))]
                let conf: Double = switch rng.next() % 5 {
                case 0: .nan
                case 1: .infinity
                case 2: -.infinity
                default: Double(rng.next() % 101) / 100.0
                }
                let resolved = tracker.resolve((code: code, confidence: conf), wordCount: Int(rng.next() % 6))
                if let resolved {
                    #expect(!resolved.isEmpty)
                }
            }

            if seed % 50 == 0 {
                let req = PolyglotTranslationRequest(id: seed, text: "line \(seed)")
                let batches = PolyglotBatching.group([("fr", req)], limit: Int(rng.next() % 4) - 2)
                #expect(batches.count == 1)
            }
        }
    }
}
