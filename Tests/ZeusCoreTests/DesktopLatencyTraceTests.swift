import Foundation
import Testing
import ZeusCore

@Suite("Desktop latency trace")
struct DesktopLatencyTraceTests {
    @Test func desktopStagesAreSeparateFromTheVoiceStagesAndInStepOrder() {
        #expect(VoiceStage.desktopStages.map(\.rawValue) == [
            "route_decided", "ax_snapshot", "frame_ready", "model_first_line", "model_reply", "review_shown",
            "review_answered", "input_posted", "settle_done", "verify_done", "stop_requested", "stop_ack",
        ])
        #expect(VoiceStage.voiceStages.allSatisfy { !$0.isDesktop })
        #expect(VoiceStage.desktopStages.allSatisfy { $0.isDesktop })
        #expect(VoiceStage.allCases.count == VoiceStage.voiceStages.count + VoiceStage.desktopStages.count)
    }

    @Test func firstMarkWinsForTheTurnAndForEachRound() {
        var trace = VoiceLatencyTrace(turnID: "t")
        trace.mark(.frameReady, atMs: 100, round: 0)
        trace.mark(.frameReady, atMs: 150, round: 0)
        trace.mark(.frameReady, atMs: 900, round: 1)
        trace.mark(.frameReady, atMs: 950, round: 1)
        #expect(trace.ms(.frameReady) == 100)
        #expect(trace.ms(.frameReady, round: 0) == 100)
        #expect(trace.ms(.frameReady, round: 1) == 900)
        #expect(trace.roundCount == 2)
    }

    @Test func negativeTimesClampAndVoiceStagesAreNotStoredPerRound() {
        var trace = VoiceLatencyTrace(turnID: "t")
        trace.mark(.inputPosted, atMs: -5, round: 0)
        trace.mark(.firstToken, atMs: 40, round: 0)
        #expect(trace.ms(.inputPosted) == 0)
        #expect(trace.ms(.firstToken) == 40)
        #expect(trace.ms(.firstToken, round: 0) == nil)
    }

    @Test func roundsPastTheCapCountForTheTurnOnly() {
        var trace = VoiceLatencyTrace(turnID: "t")
        trace.mark(.axSnapshot, atMs: 5, round: VoiceLatencyTrace.maxTrackedRounds)
        #expect(trace.ms(.axSnapshot) == 5)
        #expect(trace.roundCount == 0)
    }

    @Test func aVoiceOnlyLineIsUnchangedByTheDesktopStages() {
        var trace = VoiceLatencyTrace(turnID: "ab12cd34")
        trace.mark(.transcriptFinal, atMs: 310)
        trace.mark(.firstAudio, atMs: 1_420)
        trace.mark(.turnEnd, atMs: 4_800)
        let line = trace.logDetail
        #expect(line.hasPrefix("turn=ab12cd34 key_up=0 transcript=310 request=- first_token=- first_sentence=- tts_request=- first_audio=1420 turn_end=4800 ttfa=1420 brain=- "))
        #expect(!line.contains("route_decided"))
        #expect(!line.contains("rounds="))
        #expect(!trace.hasDesktopMarks)
    }

    @Test func stopMsIsTheDeltaFromTheRequestToTheAcknowledgement() {
        var trace = VoiceLatencyTrace(turnID: "s1")
        trace.mark(.stopRequested, atMs: 1_000, round: 0)
        trace.mark(.stopAck, atMs: 1_045, round: 0)
        #expect(trace.stopMs == 45)
        #expect(trace.logDetail.contains("stop_requested=1000 stop_ack=1045 stop_ms=45"))
        var unrequested = VoiceLatencyTrace(turnID: "s2")
        unrequested.mark(.stopAck, atMs: 500)
        #expect(unrequested.stopMs == nil, "an ack with no request has no delta to report")
    }

    @Test func aDesktopLineCarriesMillisecondsAndCountsOnly() {
        var trace = VoiceLatencyTrace(turnID: "d1")
        trace.mark(.transcriptFinal, atMs: 120)
        trace.mark(.routeDecided, atMs: 130, round: 0)
        trace.mark(.frameReady, atMs: 150, round: 0)
        trace.mark(.inputPosted, atMs: 200, round: 0)
        trace.mark(.frameReady, atMs: 900, round: 1)
        trace.mark(.verifyDone, atMs: 950, round: 1)
        trace.reason = "must not leak a control name"
        let line = trace.logDetail
        #expect(line.contains("route_decided=130 ax_snapshot=- frame_ready=150 model_first_line=- model_reply=- review_shown=- review_answered=- input_posted=200 settle_done=- verify_done=950 stop_requested=- stop_ack=- stop_ms=-"))
        #expect(line.contains("rounds=2"))
        #expect(line.contains("r1_frame_ready=900"))
        #expect(line.contains("r1_verify_done=950"))
        #expect(!line.contains("\n"))
        // Everything outside reason="..." is a key=number pair, so no transcript, screen text or name can ride along.
        let withoutReason = line.components(separatedBy: " reason=").first ?? ""
        for pair in withoutReason.split(separator: " ") {
            let value = pair.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""
            #expect(value == "-" || Int(value) != nil || ["turn", "brain", "model", "tts", "voice", "effect"].contains(String(pair.split(separator: "=").first ?? "")))
        }
    }

    @Test func theLineNeverPrintsMoreThanTheFirstEightRounds() {
        var trace = VoiceLatencyTrace(turnID: "long")
        for round in 0..<20 { trace.mark(.inputPosted, atMs: 100 * round, round: round) }
        let line = trace.logDetail
        #expect(line.contains("rounds=20"))
        #expect(line.contains("r7_input_posted="))
        #expect(!line.contains("r8_input_posted="))
    }
}
