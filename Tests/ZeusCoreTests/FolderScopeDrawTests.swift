import Testing
@testable import ZeusCore

struct FolderScopeDrawTests {
    private func cards(_ plan: FolderScopeDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherDownloadsAndDesktopAccessAreAllowed() {
        let fresh = FolderScopeDraw.plan(downloads: "Not asked", desktop: "Not asked")
        #expect(cards(fresh) == ["Folders", "Downloads: Not asked", "Desktop: Not asked"])
        #expect(FolderScopeAsk.line(downloads: "Not asked", desktop: "Not asked") == "Downloads access has not been asked, and Desktop access has not been asked.")
        #expect(fresh.boltCaption(at: 0) == "Folders")
        #expect(fresh.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Desktop: Not asked")
        #expect(fresh.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(FolderScopeAsk.line(downloads: "Allowed", desktop: "Allowed") == "Downloads access is allowed, and Desktop access is allowed.")
        #expect(FolderScopeAsk.line(downloads: "Allowed", desktop: "Off") == "Downloads access is allowed, and Desktop access is off.")
        #expect(FolderScopeAsk.line(downloads: "Off", desktop: "Allowed") == "Downloads access is off, and Desktop access is allowed.")
        #expect(FolderScopeAsk.line(downloads: "Not asked", desktop: "Allowed") == "Downloads access has not been asked, and Desktop access is allowed.")
        #expect(FolderScopeAsk.line(downloads: "Off", desktop: "Not asked") == "Downloads access is off, and Desktop access has not been asked.")
        #expect(cards(FolderScopeDraw.plan(downloads: "Yes", desktop: "Off")) == ["Folders", "Can't"])
        #expect(FolderScopeAsk.line(downloads: "Allowed", desktop: "Maybe") == "I can't read Downloads and Desktop access.")
    }

    @Test func fullDiskAccessStaysOffThisAsk() {
        #expect(FolderScopeAsk.matches("is downloads access allowed"))
        #expect(FolderScopeAsk.matches("Hey Zeus, can Zeus see the desktop?"))
        #expect(FolderScopeAsk.matches("can zeus see downloads"))
        #expect(!FolderScopeAsk.matches("is full disk access on"))
        #expect(!FolderScopeAsk.matches("how is location set"))
        #expect(!FolderScopeAsk.matches("how many usage cards are showing"))
        #expect(!FolderScopeAsk.matches("is the new chat form open"))
    }
}
