import AppKit
import Testing
@testable import Zeus

@MainActor
@Suite("Screen sharing state", .serialized)
struct WindowSharingStateTests {
    /// A refresh walks the application's windows. CI runs this suite in its own process, where no
    /// other test has created the application yet.
    init() { _ = NSApplication.shared }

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
        defer { ZeusWindowSharing.setTeleprompterPrivate(false) }
        ZeusWindowSharing.setTeleprompterPrivate(true)
        let panel = BorderlessKeyPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10))
        #expect(panel.sharingType == .none)
    }
}
