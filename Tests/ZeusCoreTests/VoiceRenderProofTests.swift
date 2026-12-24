import Foundation
import Testing
@testable import ZeusCore

/// Writes processed copies of speech files for a person to listen to later. `ZEUS_VOICE_RENDER_DIR` names
/// a folder holding `*-plain.wav` files (16-bit mono PCM). Without it, a synthetic vowel in a temporary
/// folder goes the same way, so the test is never skipped (the gate rejects skips). Plays nothing.
@Suite struct VoiceRenderProofTests {
    private static let folder = ProcessInfo.processInfo.environment["ZEUS_VOICE_RENDER_DIR"].flatMap { $0.isEmpty ? nil : $0 }

    @Test func renderBothCharactersAndPrintTheNumbers() throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-voice-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let directory: URL
        if let folder = Self.folder {
            directory = URL(fileURLWithPath: folder)
        } else {
            directory = scratch
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            try WAV.write(SyntheticVoice.vowel(), rate: 24_000, to: scratch.appendingPathComponent("vowel-plain.wav"))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix("-plain.wav") }.sorted()
        #expect(!names.isEmpty)
        print("RENDER | file | F0 Hz | F1 Hz | F2 Hz | centroid Hz | true peak dBTP | LUFS | crest dB | ms per s of audio")
        for name in names {
            let (samples, rate) = try WAV.read(directory.appendingPathComponent(name))
            report(name, samples, rate, cost: nil)
            for (character, spec) in [("steward", VoiceEffectPresets.steward), ("monolith", VoiceEffectPresets.monolith)] {
                let started = Date()
                var chain = VoiceEffectProcessor(spec: spec, sampleRate: rate)
                var out: [Float] = []
                for start in stride(from: 0, to: samples.count, by: 1_200) {
                    out += chain.process(Array(samples[start..<min(start + 1_200, samples.count)]))
                }
                out += chain.finish(tailSeconds: 0.6)
                let cost = Date().timeIntervalSince(started) * 1_000 / (Double(samples.count) / rate)
                let file = name.replacingOccurrences(of: "-plain.wav", with: "-\(character).wav")
                try WAV.write(out, rate: rate, to: directory.appendingPathComponent(file))
                report(file, out, rate, cost: cost)
                #expect(VoiceMetrics.measure(out, sampleRate: rate).truePeakDBTP < 0)
            }
        }
    }

    private func report(_ name: String, _ samples: [Float], _ rate: Double, cost: Double?) {
        let m = VoiceMetrics.measure(samples, sampleRate: rate)
        let whole: (Double?) -> String = { value in value.map { String(Int($0.rounded())) } ?? "-" }
        let tenth: (Double) -> String = { String(($0 * 10).rounded() / 10) }
        let cells: [String] = [name, whole(m.f0Hz), whole(m.formant1Hz), whole(m.formant2Hz), whole(m.spectralCentroidHz),
                               tenth(m.truePeakDBTP), tenth(m.loudnessLUFS), tenth(m.crestFactorDB), whole(cost)]
        print("RENDER | " + cells.joined(separator: " | "))
    }
}

/// Just enough of the WAV format for the proof files.
private enum WAV {
    static func read(_ url: URL) throws -> ([Float], Double) {
        let bytes = [UInt8](try Data(contentsOf: url))
        func word(_ at: Int, _ count: Int) -> Int {
            (0..<count).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
        }
        var at = 12, rate = 0.0
        while at + 8 <= bytes.count {
            let kind = String(decoding: bytes[at..<at + 4], as: UTF8.self)
            let size = word(at + 4, 4)
            if kind == "fmt " { rate = Double(word(at + 12, 4)) }
            if kind == "data" {
                let end = min(bytes.count, at + 8 + size)
                let samples: [Float] = stride(from: at + 8, to: end - 1, by: 2).map {
                    Float(Int16(bitPattern: UInt16(word($0, 2)))) / 32_768
                }
                return (samples, try #require(rate > 0 ? rate : nil))
            }
            at += 8 + size + size % 2
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    static func write(_ samples: [Float], rate: Double, to url: URL) throws {
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func number(_ value: Int, _ count: Int) { for i in 0..<count { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        text("RIFF"); number(36 + samples.count * 2, 4); text("WAVEfmt ")
        number(16, 4); number(1, 2); number(1, 2); number(Int(rate), 4); number(Int(rate) * 2, 4); number(2, 2); number(16, 2)
        text("data"); number(samples.count * 2, 4)
        for sample in samples { number(Int(max(-32_768, min(32_767, (sample * 32_767).rounded()))), 2) }
        try data.write(to: url)
    }
}
