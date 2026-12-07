import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Act and Canopy regression guards", .serialized)
struct ActCanopyGuardsTests {
    private func makeTopBar(cuesEnabled: Bool = true) -> TopBarModel {
        let suite = NSTemporaryDirectory() + "act-canopy-guards-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let model = TopBarModel(defaults: defaults)
        model.cuesEnabled = cuesEnabled
        return model
    }

    // MARK: Canopy

    @Test func earbudsPresenterStaysQuietWhenClosedNotchCuesAreOff() {
        let topBar = makeTopBar(cuesEnabled: false)
        let presenter = EarbudsNotchPresenter()
        presenter.topBar = topBar
        var spoken: [String] = []
        presenter.say = { spoken.append($0) }

        presenter.present(EarbudsCueFacts(name: "AirPods Pro", connected: true), id: "output-42", speak: true)

        #expect(topBar.cue == nil)
        #expect(spoken.isEmpty)
    }

    @Test func earbudsPresenterStaysQuietWhenOptInLightIsOff() {
        let store = SettingsStore.shared
        let previous = store.string("lights.earbuds")
        defer { store.set("lights.earbuds", previous) }
        store.set("lights.earbuds", "false")

        let topBar = makeTopBar(cuesEnabled: true)
        let presenter = EarbudsNotchPresenter()
        presenter.topBar = topBar
        var spoken: [String] = []
        presenter.say = { spoken.append($0) }

        presenter.present(EarbudsCueFacts(name: "AirPods Pro", connected: true), id: "output-42", speak: true)

        #expect(topBar.cue == nil)
        #expect(spoken.isEmpty)
    }

    @Test func earbudsPresenterRespectsProtectedNotchCueAndSpeaksOnlyWhenShown() {
        let store = SettingsStore.shared
        let previous = store.string("lights.earbuds")
        defer { store.set("lights.earbuds", previous) }
        store.set("lights.earbuds", "true")

        let topBar = makeTopBar(cuesEnabled: true)
        topBar.setCueForSnapshot(.volume(0.5, muted: false))
        let presenter = EarbudsNotchPresenter()
        presenter.topBar = topBar
        var spoken: [String] = []
        presenter.say = { spoken.append($0) }

        presenter.present(EarbudsCueFacts(name: "AirPods Pro", connected: true), id: "output-42", speak: true)
        #expect(spoken.isEmpty)
        if case .volume = topBar.cue { } else { Issue.record("protected volume cue was overwritten") }

        topBar.setCueForSnapshot(nil)
        presenter.present(EarbudsCueFacts(name: "AirPods Pro", connected: true), id: "output-42", speak: true)
        #expect(spoken.count == 1)
        if case .earbuds(_, let connected) = topBar.cue {
            #expect(connected)
        } else {
            Issue.record("expected earbuds cue on free notch")
        }
    }

    @Test func earbudsOutputWatchIgnoresTransientZeroDeviceID() {
        let watch = EarbudsOutputWatch()
        var events: [(connected: Bool, id: String)] = []
        watch.present = { facts, id, _ in events.append((facts.connected, id)) }

        watch.poll(.init(id: 10, name: "MacBook Speakers", bluetooth: false))
        #expect(events.isEmpty)

        watch.poll(.init(id: 42, name: "AirPods Pro", bluetooth: true))
        #expect(events.count == 1 && events[0].connected && events[0].id == "output-42")

        // CoreAudio transient failure returns device id 0: must not announce disconnect or reconnect.
        watch.poll(.init(id: 0, name: "Earbuds", bluetooth: false))
        watch.poll(.init(id: 42, name: "AirPods Pro", bluetooth: true))
        #expect(events.count == 1)

        watch.poll(.init(id: 10, name: "MacBook Speakers", bluetooth: false))
        #expect(events.count == 2 && !events[1].connected && events[1].id == "output-42")
    }

    @Test func aBlankIdAndAnEmptySessionDoNotPublishLevels() {
        let store = SettingsStore.shared
        let previous = store.string("lights.earbuds")
        defer { store.set("lights.earbuds", previous) }
        store.set("lights.earbuds", "true")

        let topBar = makeTopBar(cuesEnabled: true)
        let presenter = EarbudsNotchPresenter()
        presenter.topBar = topBar
        var spoken: [String] = []
        presenter.say = { spoken.append($0) }

        let connected = EarbudsCueFacts(
            name: "AirPods Pro",
            connected: true,
            parts: [EarbudsPartReading(part: .left, level: .fresh(80))]
        )
        topBar.updateEarbuds(connected, hideDetails: false)
        topBar.setCueForSnapshot(.earbuds(text: "L 80%", connected: true))
        let updated = EarbudsCueFacts(
            name: "AirPods Pro",
            connected: true,
            parts: [EarbudsPartReading(part: .left, level: .fresh(40))]
        )
        let blanks = ["", " ", "\n", "\t", "\u{00A0}", "\u{3000}", "\u{000B}", " \n\t\u{3000}"]
        for id in blanks {
            presenter.present(updated, id: id, speak: true, kind: .levels)
            presenter.present(EarbudsCueFacts(name: "AirPods Pro", connected: false), id: id, speak: true)
        }
        // The notch placeholder is not a session. A levels id of "shown" does not join it.
        presenter.present(updated, id: "shown", speak: true, kind: .levels)
        presenter.present(updated, id: " output-42 ", speak: true, kind: .levels)
        #expect(spoken.isEmpty)
        #expect(topBar.earbudsStatus?.compactLevels == "L 80%")
        #expect(topBar.cue == .earbuds(text: "L 80%", connected: true))

        presenter.present(connected, id: "output-42", speak: true)
        #expect(spoken.count == 1)
        #expect(topBar.earbudsStatus?.compactLevels == "L 80%")
        #expect(topBar.cue == .earbuds(text: "L 80%", connected: true))

        topBar.setCueForSnapshot(nil)
        for id in blanks {
            presenter.present(updated, id: id, speak: true, kind: .levels)
        }
        presenter.present(updated, id: "output-99", speak: true, kind: .levels)
        #expect(spoken.count == 1)
        #expect(topBar.cue == nil)
        #expect(topBar.earbudsStatus?.compactLevels == "L 80%")

        presenter.present(updated, id: " output-42 ", speak: true, kind: .levels)
        #expect(spoken.count == 1)
        #expect(topBar.earbudsStatus?.compactLevels == "L 40%")
        #expect(topBar.cue == .earbuds(text: "L 40%", connected: true))

        presenter.present(updated, id: "\u{200B}output-42", speak: true, kind: .levels)
        #expect(topBar.earbudsStatus?.compactLevels == "L 40%")
        #expect(topBar.cue == .earbuds(text: "L 40%", connected: true))
    }

    // MARK: Act (HandsHUD and DriveController)

    @Test func handsHUDKeyActionOnlyMatchesBareReturnAndEscape() {
        #expect(HandsHUD.keyAction(keyCode: 36, flags: []) == .accept)
        #expect(HandsHUD.keyAction(keyCode: 53, flags: []) == .dismiss)
        #expect(HandsHUD.keyAction(keyCode: 36, flags: .maskCommand) == nil)
        #expect(HandsHUD.keyAction(keyCode: 36, flags: .maskShift) == nil)
        #expect(HandsHUD.keyAction(keyCode: 36, flags: .maskAlternate) == nil)
        #expect(HandsHUD.keyAction(keyCode: 53, flags: .maskControl) == nil)
        #expect(HandsHUD.keyAction(keyCode: 49, flags: []) == nil)
    }

    @Test func leavingPeekClearsSelectionEditAndDismissesHandsHUD() {
        let notch = NotchController()
        let edit = SelectionEdit(kind: .replace, before: "hello", after: "hello world")
        HandsHUD.shared.present(edit, notch: notch)
        #expect(notch.model.presentation == .peek)
        #expect(notch.model.selectionEdit != nil)

        notch.show(.closed)
        #expect(notch.model.selectionEdit == nil)
        #expect(notch.model.presentation == .closed)
    }

    @Test func handsHUDDismissClosesEmptyPeek() {
        let notch = NotchController()
        let edit = SelectionEdit(kind: .replace, before: "a", after: "b")
        HandsHUD.shared.present(edit, notch: notch)
        #expect(notch.model.presentation == .peek)

        HandsHUD.shared.dismiss()
        #expect(notch.model.selectionEdit == nil)
        #expect(notch.model.presentation == .closed)
    }

    @Test func handsHUDOpenCoveredWindowClosesEmptyPeek() {
        let notch = NotchController()
        HandsHUD.shared.notch = notch
        HandsHUD.shared.show(preview: WorkBehindPreview(streaming: true, title: "Notes"))
        #expect(notch.model.presentation == .peek)
        #expect(notch.model.workBehind != nil)

        HandsHUD.shared.openCoveredWindow()
        #expect(notch.model.workBehind == nil)
        #expect(notch.model.presentation == .closed)
    }

    @Test func driveApprovalCardKeepsFullStepsAlongsideChangePreview() {
        let single = DrivePlan(goal: "Send message", steps: [
            .click(DriveTarget(label: "Send"), double: false),
        ])
        let singleCard = DriveController.approvalCard(single)
        #expect(NotchModel.Approval.isChangePreview(singleCard))
        #expect(singleCard.hasPrefix("Send\n"))

        let multi = DrivePlan(goal: "Reply in Mail", steps: [
            .openApp("Mail"),
            .type("See you tomorrow", into: DriveTarget(label: "Body")),
            .click(DriveTarget(label: "Send"), double: false),
        ])
        let multiCard = DriveController.approvalCard(multi)
        #expect(NotchModel.Approval.isChangePreview(multiCard))
        #expect(multiCard.contains("Reply in Mail"))
        #expect(multiCard.contains("1. Open Mail"))
        #expect(multiCard.contains("3. "))
    }
}
