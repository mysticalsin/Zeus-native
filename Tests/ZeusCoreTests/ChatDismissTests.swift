import Testing
@testable import ZeusCore

@Suite struct ChatDismissTests {
    @Test func aFinishedIdleChatArmsAndTypingOrABusyReplyDoesNot() {
        #expect(ChatDismiss.seconds == 3)
        #expect(ChatDismiss.arms(showing: true, draft: "", sending: false))
        #expect(ChatDismiss.arms(showing: true, draft: "   ", sending: false))
        #expect(!ChatDismiss.arms(showing: true, draft: "still typing", sending: false))
        #expect(!ChatDismiss.arms(showing: true, draft: "", sending: true))
        #expect(!ChatDismiss.arms(showing: false, draft: "", sending: false))
    }
}
