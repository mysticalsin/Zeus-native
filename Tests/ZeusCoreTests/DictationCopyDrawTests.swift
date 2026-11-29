import Testing
@testable import ZeusCore

struct DictationCopyDrawTests {
    private func cards(_ plan: DictationCopyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTranscribeAFileIsOnThePage() {
        let cut = DictationCopyDraw.plan(hear: "Live", copy: "Cut")
        #expect(cards(cut) == ["File", "Hear: Live", "Copy: Cut"])
        #expect(DictationCopyAsk.line(hear: "Idle", copy: "Hidden") == "Transcribe a file is on the page, and Copy is hidden.")
        #expect(DictationCopyAsk.line(hear: "Idle", copy: "All") == "Transcribe a file is on the page, and Copy is on every saved dictation.")
        #expect(DictationCopyAsk.line(hear: "Live", copy: "Cut") == "Dictation is going, Transcribe a file is still on the page, and Copy is on the rows you can see.")
        #expect(DictationCopyAsk.line(hear: "Fail", copy: "All") == "Dictation could not finish, Transcribe a file is still on the page, and Copy is on every saved dictation.")
        #expect(DictationCopyAsk.line(hear: "Fail", copy: "Hidden") == "Dictation could not finish, Transcribe a file is still on the page, and Copy is hidden.")
        #expect(cut.boltCaption(at: 0) == "File")
        #expect(cut.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Copy: Cut")
        #expect(cut.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DictationCopyDraw.plan(hear: "Busy", copy: "All")) == ["File", "Can't"])
        #expect(DictationCopyAsk.line(hear: "Idle", copy: "Some") == "I can't read the dictation file button.")
    }

    @Test func theSavedCountAndTheLivePhaseStayOffThisAsk() {
        #expect(DictationCopyAsk.matches("is transcribe a file on the dictation page"))
        #expect(DictationCopyAsk.matches("Hey Zeus, is copy on the dictation history?"))
        #expect(DictationCopyAsk.matches("how's the dictation file button set"))
        #expect(DictationCopyAsk.matches("is dictation going while a file can be transcribed"))
        #expect(!DictationCopyAsk.matches("is dictation on"))
        #expect(!DictationCopyAsk.matches("how many dictations are saved"))
        #expect(!DictationCopyAsk.matches("does the dictation history show every one"))
        #expect(!DictationCopyAsk.matches("how is dictation"))
        #expect(!DictationCopyAsk.matches("what does the scribe notice button say"))
        #expect(!DictationCopyAsk.matches("what does the prompter pause button say"))
    }
}
