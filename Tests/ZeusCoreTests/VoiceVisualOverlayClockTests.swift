import Foundation
import Testing
@testable import ZeusCore

@Suite struct VoiceVisualOverlayClockTests {
    @Test func providerSamplesAndPlayheadMarksMoveTheOverlayClock() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        try clock.apply(event("audioMetadata", #"{"phraseId":"ramp","sampleRate":16000,"sampleCount":8000}"#))
        try clock.apply(event("alignment", #"{"phraseId":"question","startSample":0,"sampleCount":16000}"#))
        try clock.apply(event("alignment", #"{"phraseId":"ramp","startSample":0,"sampleCount":8000}"#))
        try clock.apply(cue("question", phrase: "question", atMs: 0, duration: 400))
        try clock.apply(cue("ramp", phrase: "ramp", atMs: 0, duration: 400))
        #expect(clock.playhead == 0)
        #expect(clock.source == .idle)
        #expect(clock.visibleCues().isEmpty)
        #expect(clock.phrases.map(\.startSample) == [0, 16_000])

        try clock.deliver(sampleRate: 16_000, sampleCount: 8_000)
        #expect(clock.playhead == 8_000)
        #expect(clock.playheadMs == 500)
        #expect(clock.source == .speechSamples)
        #expect(clock.revealedPhraseIds() == ["question"])
        #expect(clock.visibleCues().map(\.cueId) == ["question"])
        #expect(clock.visibleCues()[0].timing == .late(latenessMs: 100))

        clock.pause()
        try clock.deliver(sampleRate: 16_000, sampleCount: 8_000)
        try clock.reportRendered(phraseId: "ramp", startSample: 16_000, sampleCount: 8_000, sampleRate: 16_000)
        #expect(clock.playhead == 8_000)
        #expect(clock.visibleCues().map(\.cueId) == ["question"])

        clock.resume()
        try clock.reportRendered(phraseId: "ramp", startSample: 16_000, sampleCount: 8_000, sampleRate: 16_000)
        #expect(clock.playhead == 16_000)
        #expect(clock.playheadMs == 1_000)
        #expect(clock.source == .playheadMark)
        #expect(clock.revealedPhraseIds() == ["question", "ramp"])
        #expect(clock.visibleCues().map(\.cueId) == ["question", "ramp"])
        #expect(clock.visibleCues()[1].timing == .due(onsetErrorMs: 0))

        try clock.reportRendered(phraseId: "question", startSample: 8_000, sampleCount: 1, sampleRate: 16_000)
        #expect(clock.playhead == 16_000)

        clock.cancel()
        #expect(clock.visibleCues().isEmpty)
        try clock.deliver(sampleRate: 16_000, sampleCount: 8_000)
        try clock.reportRendered(phraseId: "ramp", startSample: 24_000, sampleCount: 1, sampleRate: 16_000)
        #expect(clock.playhead == 16_000)
        #expect(clock.visibleCues().isEmpty)
        clock.resume()
        #expect(clock.cancelled)
        #expect(clock.playhead == 16_000)
    }

    @Test func anAlignmentMarkHoldsTheCueUntilSamplesReachIt() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(event("alignment", #"{"phraseId":"question","startSample":8000,"sampleCount":8000}"#))
        try clock.apply(event("alignment", #"{"phraseId":"question","startSample":8000,"sampleCount":8000}"#))
        try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        try clock.apply(cue("question", phrase: "question", atMs: 0, duration: 400))
        #expect(clock.playhead == 0)
        #expect(clock.source == .idle)
        #expect(clock.marks == [VoiceVisualPlayheadMark(phraseId: "question", startSample: 8_000, sampleCount: 8_000, rendered: false)])
        #expect(clock.visibleCues().isEmpty)

        try clock.deliver(sampleRate: 16_000, sampleCount: 4_000)
        #expect(clock.playhead == 4_000)
        #expect(clock.source == .speechSamples)
        #expect(clock.visibleCues().isEmpty)

        try clock.deliver(sampleRate: 16_000, sampleCount: 4_000)
        #expect(clock.playhead == 8_000)
        #expect(clock.visibleCues().map(\.cueId) == ["question"])
        #expect(clock.visibleCues()[0].timing == .due(onsetErrorMs: 0))

        try clock.deliver(sampleRate: 16_000, sampleCount: 8_000)
        #expect(clock.visibleCues()[0].timing == .late(latenessMs: 100))
    }

    @Test func aProviderRateConvertsOntoTheClockWithoutAWallClock() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(cue("plain", phrase: nil, atMs: 0, duration: 2_000))
        #expect(clock.visibleCues().isEmpty)
        try clock.deliver(sampleRate: 24_000, sampleCount: 24_000)
        #expect(clock.playhead == 16_000)
        #expect(clock.playheadMs == 1_000)
        #expect(clock.source == .speechSamples)
        #expect(clock.visibleCues().map(\.cueId) == ["plain"])
        #expect(clock.visibleCues()[0].timing == .due(onsetErrorMs: 1_000))

        var remainder = try VoiceVisualOverlayClock(generationId: "g1")
        try remainder.deliver(sampleRate: 48_000, sampleCount: 1)
        #expect(remainder.playhead == 0)
        #expect(remainder.source == .idle)
        remainder.pause()
        try remainder.deliver(sampleRate: 48_000, sampleCount: 2)
        remainder.resume()
        try remainder.deliver(sampleRate: 48_000, sampleCount: 2)
        #expect(remainder.playhead == 1)
        #expect(remainder.playheadMs == 0)
        #expect(remainder.source == .speechSamples)

        var marked = try VoiceVisualOverlayClock(generationId: "g1")
        try marked.apply(cue("ramp", phrase: "ramp", atMs: 0, duration: 400))
        try marked.reportRendered(phraseId: "ramp", startSample: 0, sampleCount: 24_000, sampleRate: 24_000)
        #expect(marked.playhead == 0)
        #expect(marked.source == .playheadMark)
        #expect(marked.visibleCues().map(\.cueId) == ["ramp"])
        try marked.reportRendered(phraseId: "ramp", startSample: 24_000, sampleCount: 8_000, sampleRate: 24_000)
        #expect(marked.playhead == 16_000)
        #expect(marked.visibleCues()[0].timing == .late(latenessMs: 600))

        try marked.deliver(sampleRate: 48_000, sampleCount: 2)
        try marked.reportRendered(phraseId: "ramp", startSample: 48_000, sampleCount: 8_000, sampleRate: 24_000)
        #expect(marked.playhead == 32_000)
        try marked.deliver(sampleRate: 48_000, sampleCount: 1)
        #expect(marked.playhead == 32_000)
    }

    @Test func aConflictingPhraseAndABadSampleRateAreRefused() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        try clock.apply(event("audioMetadata", #"{"phraseId":"ramp","sampleRate":24000,"sampleCount":24000}"#))
        #expect(clock.phrases.map(\.startSample) == [0, 16_000])
        #expect(throws: VoiceVisualFailure.conflictingDuplicate) {
            try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":8000}"#))
        }
        #expect(clock.phrases.count == 2)
        #expect(clock.playhead == 0)
        #expect(throws: VoiceVisualFailure.outOfRange("sampleRate")) {
            try clock.deliver(sampleRate: 1_000, sampleCount: 1_000)
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try clock.apply(event("alignment", #"{"phraseId":"question","startSample":0,"sampleCount":16001}"#))
        }
        #expect(clock.marks.isEmpty)
        #expect(clock.playhead == 0)
        #expect(throws: VoiceVisualFailure.executableContent) {
            try clock.apply(event("audioMetadata", #"{"phraseId":"https://evil.example","sampleRate":16000,"sampleCount":8000}"#))
        }
        #expect(clock.phrases.count == 2)
        #expect(throws: VoiceVisualFailure.staleGeneration) {
            try clock.apply(event("audioMetadata", #"{"phraseId":"other","sampleRate":16000,"sampleCount":8000}"#, generationId: "g2"))
        }
        #expect(clock.phrases.count == 2)
        #expect(throws: VoiceVisualFailure.outOfRange("sampleRate")) {
            _ = try VoiceVisualOverlayClock(sampleRate: 1_000, generationId: "g1")
        }
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try clock.apply(event("audioMetadata", #"{"phraseId":"tiny","sampleRate":96000,"sampleCount":1}"#))
        }
        #expect(clock.phrases.count == 2)

        try clock.apply(event("cancellation", #"{"reason":"barge-in"}"#))
        #expect(clock.cancelled)
        try clock.deliver(sampleRate: 16_000, sampleCount: 16_000)
        #expect(clock.playhead == 0)
        try clock.apply(cue("later", phrase: "question", atMs: 0, duration: 400))
        #expect(clock.visibleCues().isEmpty)
    }

    @Test func aRateChangeDoesNotSpendAnotherRatesRemainder() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.deliver(sampleRate: 48_000, sampleCount: 1)
        #expect(clock.playhead == 0)
        #expect(clock.source == .idle)
        try clock.deliver(sampleRate: 16_000, sampleCount: 1)
        #expect(clock.playhead == 1)
        #expect(clock.source == .speechSamples)

        var held = try VoiceVisualOverlayClock(generationId: "g1")
        try held.deliver(sampleRate: 48_000, sampleCount: 2)
        try held.reportRendered(phraseId: "ramp", startSample: 16_000, sampleCount: 1, sampleRate: 16_000)
        #expect(held.playhead == 16_000)
        try held.deliver(sampleRate: 48_000, sampleCount: 1)
        #expect(held.playhead == 16_000)
    }

    @Test func pauseKeepsACueThatSpeechAlreadyReached() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(cue("plain", phrase: nil, atMs: 0, duration: 2_000))
        try clock.deliver(sampleRate: 16_000, sampleCount: 16_000)
        #expect(clock.visibleCues()[0].timing == .due(onsetErrorMs: 1_000))
        clock.pause()
        try clock.deliver(sampleRate: 16_000, sampleCount: 16_000)
        #expect(clock.playhead == 16_000)
        #expect(clock.visibleCues().map(\.cueId) == ["plain"])
        #expect(clock.visibleCues()[0].timing == .due(onsetErrorMs: 1_000))
        clock.resume()
        try clock.deliver(sampleRate: 16_000, sampleCount: 16_000)
        #expect(clock.playhead == 32_000)
        #expect(clock.visibleCues()[0].timing == .due(onsetErrorMs: 2_000))
    }

    @Test func anEarlyAlignmentPastThePhraseDoesNotBlockThatPhrase() throws {
        var clock = try VoiceVisualOverlayClock(generationId: "g1")
        try clock.apply(event("alignment", #"{"phraseId":"question","startSample":0,"sampleCount":100}"#))
        try clock.apply(event("alignment", #"{"phraseId":"question","startSample":20000,"sampleCount":1}"#))
        #expect(throws: VoiceVisualFailure.outOfRange("sampleCount")) {
            try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        }
        #expect(clock.phrases.isEmpty)
        #expect(clock.marks.isEmpty)
        #expect(clock.playhead == 0)
        try clock.apply(event("audioMetadata", #"{"phraseId":"question","sampleRate":16000,"sampleCount":16000}"#))
        #expect(clock.phrases.map(\.id) == ["question"])
        #expect(clock.marks == [VoiceVisualPlayheadMark(phraseId: "question", startSample: 0, sampleCount: 100, rendered: false)])
        #expect(clock.playhead == 0)
    }

    private func event(_ type: String, _ payload: String, generationId: String = "g1") throws -> VoiceVisualEvent {
        let json = #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"\#(generationId)","seq":0,"type":"\#(type)","payload":\#(payload)}"#
        return try JSONDecoder().decode(VoiceVisualEvent.self, from: Data(json.utf8))
    }

    private func cue(_ id: String, phrase: String?, atMs: Int, duration: Int) throws -> VoiceVisualEvent {
        let phraseField = phrase.map { #","phraseId":"\#($0)""# } ?? ""
        let payload = #"{"cueId":"\#(id)"\#(phraseField),"clock":"turnAudioMs","atMs":\#(atMs),"durationMs":\#(duration),"ops":[{"op":"reveal","objectId":"\#(id)","durationMs":\#(duration)}]}"#
        return try event("visualCue", payload)
    }
}
