import AppKit
import Testing
@testable import Zeus

@MainActor
@Suite("Screen sharing state", .serialized)
struct WindowSharingStateTests {
    @Test func theTeleprompterPrivateSessionSurvivesEveryRefresh() {
        defer { ZeusWindowSharing.setTeleprompterPrivate(false) }
        ZeusWindowSharing.setTeleprompterPrivate(true)
        // A refresh that knows nothing about the teleprompter, such as the menu closing.
        ZeusWindowSharing.refreshFromAppState(force: true)
        #expect(ZeusWindowSharing.teleprompterPrivate)
        #expect(!ZeusWindowSharing.visibleInShare(showInScreenSharing: true, meetingActive: false))
        ZeusWindowSharing.setTeleprompterPrivate(false)
        #expect(ZeusWindowSharing.visibleInShare(showInScreenSharing: true, meetingActive: false))
    }

    @Test func aNewPanelStartsHiddenWhileTheSessionIsPrivate() {
        _ = NSApplication.shared
        defer { ZeusWindowSharing.setTeleprompterPrivate(false) }
        ZeusWindowSharing.setTeleprompterPrivate(true)
        let panel = BorderlessKeyPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10))
        #expect(panel.sharingType == .none)
    }
}
