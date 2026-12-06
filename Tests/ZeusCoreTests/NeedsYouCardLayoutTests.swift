import CoreGraphics
import Testing
@testable import ZeusCore

@Suite("Needs you permission card")
struct NeedsYouCardLayoutTests {
    private let notch: CGFloat = 184

    @Test func aPermissionCardKeepsTheActionAndTheNeedsYouLabel() {
        #expect(NeedsYouCardLayout.status == "Needs you")
        #expect(NeedsYouCardLayout.approveTitle == "Approve")
        #expect(NeedsYouCardLayout.denyTitle == "Deny")
        #expect(NeedsYouCardLayout.actionIsClear(NeedsYouCardLayout.approveTitle))
        #expect(NeedsYouCardLayout.actionIsClear(NeedsYouCardLayout.denyTitle))
        #expect(NeedsYouCardLayout.actionIsClear("Accept"))
        #expect(!NeedsYouCardLayout.actionIsClear("Appr"))
        #expect(!NeedsYouCardLayout.actionIsClear("Details hidden"))
        #expect(NeedsYouCardLayout.actionLabelWidth >= 64)

        let width = NeedsYouCardLayout.islandWidth(notchWidth: notch, floor: 440)
        let shoulder = NeedsYouCardLayout.shoulderWidth(island: width, notchWidth: notch)
        #expect(shoulder + 0.01 >= NeedsYouCardLayout.shoulderContent)
        #expect(NeedsYouCardLayout.status.count == 9)

        let hidden = NeedsYouCardLayout.body(command: "rm -rf /secret/path", detailsHidden: true, inMeeting: false, offersAccept: false)
        #expect(hidden.contains("Approve or Deny"))
        #expect(!hidden.contains("secret"))
        #expect(!hidden.contains(NeedsYouCardLayout.retiredStub))
        #expect(NeedsYouCardLayout.commandExtra(text: "ls") == NeedsYouCardLayout.stackedActionRow)
    }

    @Test func aLongCommandWrapsInsteadOfOneEllipsizedLine() {
        let path = "/Users/tony/Library/ApplicationSupport/Zeus/very/long/permission/path"
        #expect(!path.contains(" "))
        let wrapped = NeedsYouCardLayout.wrapping(path)
        #expect(wrapped.contains("\u{200B}"))
        #expect(NeedsYouCardLayout.bodyLines(path) > 1)
        #expect(NeedsYouCardLayout.bodyLines(wrapped) == NeedsYouCardLayout.bodyLines(path))
        #expect(NeedsYouCardLayout.commandExtra(text: path) > NeedsYouCardLayout.stackedActionRow)
        let shown = NeedsYouCardLayout.body(command: path, detailsHidden: false, inMeeting: false, offersAccept: false)
        #expect(shown.contains("\u{200B}"))
        #expect(!shown.contains("..."))
    }

    @Test func aHiddenPermissionNamesTheChoiceAndDropsTheCommand() {
        let command = "bash -lc 'echo secret-token'"
        let settings = NeedsYouCardLayout.body(command: command, detailsHidden: true, inMeeting: false, offersAccept: false)
        #expect(settings.contains("Approve or Deny here"))
        #expect(settings.contains("Settings > Privacy"))
        #expect(!settings.contains("secret-token"))
        #expect(!settings.contains(NeedsYouCardLayout.retiredStub))
        #expect(settings != NeedsYouCardLayout.meetingStub)

        let meeting = NeedsYouCardLayout.body(command: command, detailsHidden: true, inMeeting: true, offersAccept: false)
        #expect(meeting.contains("during this meeting"))
        #expect(meeting.contains("Approve or Deny here"))
        #expect(!meeting.contains("secret-token"))
        #expect(!meeting.contains(NeedsYouCardLayout.meetingStub))

        let accept = NeedsYouCardLayout.body(command: command, detailsHidden: true, inMeeting: false, offersAccept: true)
        #expect(accept.contains("Accept or Deny"))
        #expect(!accept.contains("Approve or Deny"))
        #expect(!accept.contains("secret-token"))
    }

    @Test func theNeedsYouShoulderFitsBesideAHardwareNotch() {
        let floor: CGFloat = 440
        let width = NeedsYouCardLayout.islandWidth(notchWidth: notch, floor: floor)
        #expect(width > floor)
        let shoulder = NeedsYouCardLayout.shoulderWidth(island: width, notchWidth: notch)
        #expect(shoulder + 0.01 >= NeedsYouCardLayout.shoulderContent)
        #expect(NeedsYouCardLayout.islandWidth(notchWidth: .nan, floor: floor) == floor)
        #expect(NeedsYouCardLayout.islandWidth(notchWidth: -4, floor: .nan) >= 0)
    }

    @Test func theStackedPermissionCardStaysInsideTheNotchWindow() {
        let huge = String(repeating: "m", count: 4_000)
        #expect(NeedsYouCardLayout.bodyLines(huge) == NeedsYouCardLayout.bodyLineLimit)
        let extra = NeedsYouCardLayout.commandExtra(text: huge)
        let drop = CGFloat(TopBarPosition.maximum)
        let bar: CGFloat = 32
        let base: CGFloat = 98
        #expect(drop + bar + base + extra <= GlanceTopBar.windowHeight)
        #expect(extra >= NeedsYouCardLayout.stackedActionRow)
    }
}
