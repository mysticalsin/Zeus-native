import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct WalkthroughPathTests {
    private func center(_ frame: CGRect) -> CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    @Test func topbarJourneyAdvancesOncePerVerifiedTab() {
        let standard = WalkthroughTopBarPath.standard(reduceMotion: true)
        #expect(standard.liveHostAvailable == false)
        #expect(standard.controls[0].tabID == "home")
        #expect(standard.controls[1].tabID == "music")
        #expect(standard.controls[2].tabID == "tiling")
        #expect(standard.controls.last?.id == "topbar.more")
        #expect(standard.controls.count == WalkthroughTopBarPath.defaultRow.count + 1)
        #expect(standard.controls.contains { $0.tabID == "music" } == true)
        #expect(standard.controls.contains { $0.tabID == "todo" } == false)
        let home = standard.controls[0]
        #expect(home.frame.minX == GlanceTopBar.tabRowInset + GlanceTopBar.capsuleInset.width)
        #expect(home.frame.minY == GlanceTopBar.tabRowTop + GlanceTopBar.capsuleInset.height)
        #expect(home.frame.width == GlanceTopBar.selectedPillWidth(title: "Home"))
        #expect(home.frame.height == GlanceTopBar.selectedPill.height)
        #expect(home.textAlternative == "Home")
        let music = standard.controls[1]
        #expect(music.frame.minX == home.frame.maxX + GlanceTopBar.tabSpacing)
        #expect(music.frame.width == GlanceTopBar.tabIcon + 2 * GlanceTopBar.tabPadding)
        #expect(music.textAlternative == "Music")
        let tiling = standard.controls[2]
        #expect(tiling.frame.minX == music.frame.maxX + GlanceTopBar.tabSpacing)
        #expect(tiling.frame.width == GlanceTopBar.tabIcon + 2 * GlanceTopBar.tabPadding)
        #expect(tiling.textAlternative == "Tiling: arrange your windows from the keyboard")
        let more = standard.controls[standard.controls.count - 1]
        #expect(more.frame.minX == GlanceTopBar.bodyWidth - GlanceTopBar.rowTrailing - GlanceTopBar.moreSize)
        #expect(more.frame.width == GlanceTopBar.moreSize)

        let withMusic = WalkthroughTopBarPath.make(tabIDs: ["music", "home", "music", "not-a-tab"])
        #expect(withMusic.controls.map(\.tabID) == ["home", "music", nil])
        #expect(withMusic.controls[1].textAlternative == "Music")

        var journey = WalkthroughPathJourney.start(WalkthroughTopBarPath.make(tabIDs: ["home", "tiling"], reduceMotion: true))
        #expect(journey.liveHostOpened == false)
        #expect(journey.commandsIssued.isEmpty)
        #expect(journey.lastEffects.contains { effect in
            if case .showGuidance(let id, _, let label, true, _) = effect {
                return id == "topbar.home" && label.contains("Home") && label.contains("Shown at once.")
                    && label.contains("Pause, skip, back, or cancel from the keyboard.")
            }
            return false
        })
        let first = journey.path.controls[0]
        let second = journey.path.controls[1]
        journey.pointer(at: center(first.frame))
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.state.index == 0)
        journey.pointer(at: CGPoint(x: first.frame.maxX + 1, y: first.frame.midY))
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.state.phase == .guiding)
        journey.pointer(at: center(second.frame))
        #expect(journey.state.receipts.isEmpty)
        if case .recovering(.wrongAction) = journey.state.phase {} else { Issue.record("a different tab stays on this step") }
        journey.reground(captureRevision: 1)
        #expect(journey.state.phase == .guiding)
        let revision = journey.state.revision
        journey.verified()
        #expect(journey.state.receipts == [WalkthroughMachine.Receipt(stepID: "topbar.home", clickVerified: true, confirmedByUser: false, skipped: false)])
        journey.verified(revision: revision)
        #expect(journey.state.receipts.count == 1)
        #expect(journey.state.index == 1)
        journey.verified()
        journey.verified()
        #expect(journey.state.phase == .finished)
        #expect(journey.state.receipts.count == 3)
        #expect(journey.commandsIssued.isEmpty)
        #expect(journey.liveHostOpened == false)

        var row = WalkthroughPathJourney.start(standard)
        for _ in row.path.controls {
            row.verified()
        }
        #expect(row.state.phase == .finished)
        #expect(row.state.receipts.count == standard.controls.count)
        var everyTabVerified = true
        for receipt in row.state.receipts where !receipt.clickVerified || receipt.skipped || receipt.confirmedByUser {
            everyTabVerified = false
        }
        #expect(everyTabVerified)
        let finished = row.state.receipts.count
        row.verified()
        #expect(row.state.receipts.count == finished)
        #expect(row.commandsIssued.isEmpty)
        #expect(row.liveHostOpened == false)
    }

    @Test func musicJourneyDoesNotPlayAndOmitsNextOnChrome() {
        let chrome = WalkthroughMusicPath.make(source: .chrome, playing: true)
        #expect(chrome.controls.map(\.id) == [WalkthroughMusicPath.playPause, WalkthroughMusicPath.openPlayer])
        #expect(chrome.controls[0].textAlternative == "Pause on the Music page.")
        #expect(chrome.controls[1].textAlternative == "Open Chrome on the Music page.")
        #expect(chrome.control(id: WalkthroughMusicPath.next) == nil)
        #expect(chrome.otherControls.isEmpty)
        #expect(chrome.liveHostAvailable == false)

        let idle = WalkthroughMusicPath.make(source: .idle, playing: true)
        #expect(idle.controls.map(\.id) == [WalkthroughMusicPath.playPause, WalkthroughMusicPath.next, WalkthroughMusicPath.openPlayer])
        #expect(idle.controls[0].textAlternative == "Play on the Music page.")
        #expect(idle.controls[2].textAlternative == "Open Music on the Music page.")
        #expect(idle.otherControls.map(\.id) == [
            WalkthroughMusicPath.shuffle, WalkthroughMusicPath.previous, WalkthroughMusicPath.repeatMode, WalkthroughMusicPath.lyrics,
        ])
        let play = idle.controls[0]
        #expect(play.frame.width == 35)
        #expect(idle.otherControls[0].frame.width == 32)

        let spotify = WalkthroughMusicPath.make(source: .spotify, playing: false)
        #expect(spotify.controls[2].textAlternative == "Open Spotify on the Music page.")
        #expect(spotify.controls[0].textAlternative == "Play on the Music page.")

        var journey = WalkthroughPathJourney.start(idle)
        journey.pointer(at: center(play.frame))
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.state.index == 0)
        journey.pointer(at: center(idle.otherControls[0].frame))
        #expect(journey.state.receipts.isEmpty)
        if case .recovering(.wrongAction) = journey.state.phase {} else { Issue.record("shuffle is not the play step") }
        #expect(journey.commandsIssued.isEmpty)
        journey.reground(captureRevision: 1)
        journey.pointer(at: center(idle.control(id: WalkthroughMusicPath.lyrics)!.frame))
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.commandsIssued.isEmpty)

        var playback = WalkthroughPathJourney.start(WalkthroughMusicPath.make(source: .music, playing: true))
        playback.arm(.accessibility, scoped: true)
        let refused = playback.revalidate(captureRevision: 1)
        #expect(refused.contains(.refuseAutomation("Use the app's own control for this step.")))
        #expect(playback.commandsIssued.isEmpty)
        #expect(playback.state.index == 0)

        var armed = WalkthroughPathJourney.start(WalkthroughMusicPath.make(source: .music, playing: true))
        let stale = armed.revalidate(captureRevision: 1)
        #expect(stale.contains(.refuseAutomation("Automation was not authorized for this step.")))
        armed.arm(.appAPI, scoped: true)
        let moved = armed.revalidate(captureRevision: 0)
        #expect(moved.contains(.refuseAutomation("The control moved. Automation did not run.")))
        #expect(armed.commandsIssued.isEmpty)
        #expect(armed.liveHostOpened == false)

        var fresh = WalkthroughPathJourney.start(WalkthroughMusicPath.make(source: .music, playing: true))
        fresh.arm(.appAPI, scoped: true)
        let ready = fresh.revalidate(captureRevision: 1)
        #expect(ready.contains(.performAutomation(stepID: WalkthroughMusicPath.playPause, targetID: WalkthroughMusicPath.playPause, captureRevision: 1)))
        #expect(fresh.commandsIssued.isEmpty)
        #expect(fresh.liveHostOpened == false)
        #expect(fresh.state.receipts.isEmpty)
        let revision = fresh.state.revision
        fresh.verified()
        #expect(fresh.state.receipts.count == 1)
        #expect(fresh.state.receipts[0].clickVerified == true)
        fresh.verified(revision: revision)
        #expect(fresh.state.receipts.count == 1)
        #expect(fresh.commandsIssued.isEmpty)
        #expect(fresh.liveHostOpened == false)
        #expect(fresh.path.liveHostAvailable == false)
    }

    @Test func whiteboardJourneyKeepsEmptyGlassAndDoesNotOpenAPanel() {
        let path = WalkthroughWhiteboardPath.make(reduceMotion: true)
        #expect(path.liveHostAvailable == false)
        #expect(path.controls.map(\.id) == [WalkthroughWhiteboardPath.penID, WalkthroughWhiteboardPath.inkID, WalkthroughWhiteboardPath.doneID])
        var journey = WalkthroughPathJourney.start(path)
        #expect(journey.liveHostOpened == false)
        let pen = path.controls[0]
        let ink = path.controls[1]
        let done = path.controls[2]
        journey.pointer(at: center(pen.frame))
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.state.phase == .guiding)
        journey.pointer(at: center(ink.frame))
        #expect(journey.state.receipts.isEmpty)
        if case .recovering(.wrongAction) = journey.state.phase {} else { Issue.record("empty glass does not choose the pen") }
        journey.reground(captureRevision: 1)
        journey.verified()
        #expect(journey.state.index == 1)
        #expect(journey.state.receipts.count == 1)
        journey.pointer(at: CGPoint(x: ink.frame.maxX, y: ink.frame.midY))
        #expect(journey.state.receipts.count == 1)
        #expect(journey.state.index == 1)
        journey.verified(travel: 3.9)
        journey.verified(method: .accessibilityEvent, travel: 4)
        journey.verified(method: .resultingState, travel: .nan)
        journey.verified(method: .resultingState, travel: -1)
        #expect(journey.state.receipts.count == 1)
        #expect(journey.state.index == 1)
        journey.verified(method: .resultingState, travel: WalkthroughWhiteboardPath.minimumStrokeTravel)
        #expect(journey.state.receipts.count == 2)
        #expect(journey.state.receipts[1].stepID == WalkthroughWhiteboardPath.inkID)
        #expect(journey.state.receipts[1].clickVerified == true)
        #expect(journey.state.index == 2)
        journey.pointer(at: center(done.frame))
        #expect(journey.state.receipts.count == 2)
        journey.verified()
        #expect(journey.state.phase == .finished)
        #expect(journey.state.receipts.count == 3)
        #expect(journey.commandsIssued.isEmpty)
        #expect(journey.liveHostOpened == false)
    }

    @Test func heyClickyRingClickDoesNotBecomeAWalkthroughReceipt() {
        let path = WalkthroughHeyClickyPath.make(reduceMotion: true)
        #expect(path.liveHostAvailable == false)
        #expect(path.controls[0].needsAccessibility)
        #expect(path.controls[1].needsAccessibility)
        var journey = WalkthroughPathJourney.start(path)
        #expect(journey.state.guide.id == "heyClicky")
        #expect(journey.lastEffects.contains { effect in
            if case .showGuidance(let id, _, let label, true, _) = effect {
                return id == WalkthroughHeyClickyPath.shareID && label.contains("Click Share.")
                    && label.contains("Shown at once.")
            }
            return false
        })
        let share = path.controls[0]
        let copy = path.controls[1]
        journey.pointer(at: CGPoint(x: share.frame.maxX + 1, y: share.frame.midY))
        #expect(journey.ringIndex == 0)
        #expect(journey.state.receipts.isEmpty)
        #expect(journey.state.phase == .guiding)
        journey.pointer(at: CGPoint(x: share.frame.maxX, y: share.frame.midY))
        #expect(journey.ringIndex == 1)
        #expect(journey.state.index == 0)
        #expect(journey.state.receipts.isEmpty)
        journey.pointer(at: center(share.frame))
        #expect(journey.ringIndex == 1)
        #expect(journey.state.receipts.isEmpty)
        let revision = journey.state.revision
        journey.verified()
        #expect(journey.state.index == 1)
        #expect(journey.state.receipts.count == 1)
        #expect(journey.state.receipts[0].clickVerified == true)
        #expect(journey.ringIndex == 1)
        journey.verified(revision: revision)
        #expect(journey.state.receipts.count == 1)
        #expect(journey.state.index == 1)
        journey.verified()
        #expect(journey.state.phase == .finished)
        #expect(journey.commandsIssued.isEmpty)
        #expect(journey.liveHostOpened == false)

        var armed = WalkthroughPathJourney.start(path)
        armed.arm(.accessibility, scoped: true)
        let ran = armed.revalidate(captureRevision: 1)
        #expect(ran.contains(.performAutomation(stepID: WalkthroughHeyClickyPath.shareID, targetID: WalkthroughHeyClickyPath.shareID, captureRevision: 1)))
        #expect(armed.state.index == 0)
        #expect(armed.state.receipts.isEmpty)
        #expect(armed.commandsIssued.isEmpty)
        #expect(armed.liveHostOpened == false)
        armed.pointer(at: center(copy.frame))
        #expect(armed.ringIndex == 0)
        #expect(armed.state.receipts.isEmpty)
    }
}
