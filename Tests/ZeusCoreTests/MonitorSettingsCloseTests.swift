import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Monitor preview and Settings Close")
struct MonitorSettingsCloseTests {
    @Test func oneClickOnATileSelectsAndFillsWhenRecordingIsGranted() {
        let effect = RecordlyMonitorPreview.decide(
            place: .tile(7), count: 1, canChoose: true, isSelected: false, screenRecordingGranted: true
        )
        #expect(effect == .show(displayID: 7, select: true, refreshStill: true))
        #expect(RecordlyMonitorPreview.stage(refreshStill: true, sourcesPressed: false) == .still)
    }

    @Test func oneClickOnAChipOrTheMonitorIconRefreshesTheSelectedScreen() {
        let chip = RecordlyMonitorPreview.decide(
            place: .chip(3), count: 1, canChoose: true, isSelected: true, screenRecordingGranted: true
        )
        let icon = RecordlyMonitorPreview.decide(
            place: .monitorIcon, count: 1, canChoose: true, isSelected: true, screenRecordingGranted: true
        )
        #expect(chip == .show(displayID: 3, select: true, refreshStill: true))
        #expect(icon == .refreshSelected(refreshStill: true))
    }

    @Test func aStillIsNotTakenUntilScreenRecordingIsGranted() {
        let effect = RecordlyMonitorPreview.decide(
            place: .tile(4), count: 1, canChoose: true, isSelected: false, screenRecordingGranted: false
        )
        #expect(effect == .show(displayID: 4, select: true, refreshStill: false))
        #expect(RecordlyMonitorPreview.stage(refreshStill: false, sourcesPressed: false) == .diagram)
    }

    @Test func sourcesReturnsToTheMonitorDiagram() {
        #expect(RecordlyMonitorPreview.stage(refreshStill: true, sourcesPressed: true) == .diagram)
    }

    @Test func aLockedMonitorAndADoubleClickDoNotOpenTheStill() {
        let locked = RecordlyMonitorPreview.decide(
            place: .tile(1), count: 1, canChoose: false, isSelected: false, screenRecordingGranted: true
        )
        let doubled = RecordlyMonitorPreview.decide(
            place: .chip(1), count: 2, canChoose: true, isSelected: false, screenRecordingGranted: true
        )
        let bareIcon = RecordlyMonitorPreview.decide(
            place: .monitorIcon, count: 1, canChoose: true, isSelected: false, screenRecordingGranted: true
        )
        #expect(locked == .blocked)
        #expect(doubled == .pass)
        #expect(bareIcon == .blocked)
    }

    @Test func settingsAndCloseKeepAFullHitBesideTheEarbudReadout() {
        let contentWidth: CGFloat = 870 - 24 - 13
        let full = TopBarHeaderChrome.placement(
            contentWidth: contentWidth, button: 30, buttonSpacing: 4, clusterGap: 4, accessoryWidth: 96
        )
        let shrunk = TopBarHeaderChrome.placement(
            contentWidth: contentWidth, button: 28, buttonSpacing: 4, clusterGap: 4, accessoryWidth: 96
        )
        #expect(TopBarHeaderChrome.controlsFit(full, minimumHit: 30))
        #expect(TopBarHeaderChrome.controlsFit(shrunk, minimumHit: 30) == false)
        #expect(full.origin(.settings) + 30 <= full.origin(.close))
        #expect(full.origin(.close) + 30 <= full.origin(.more))
        #expect(full.origin(.more) + 30 <= contentWidth + 0.01)
        #expect(full.capsuleMaxWidth > 0)
        #expect(TopBarHeaderChrome.Control.settings.command == .openSettings)
        #expect(TopBarHeaderChrome.Control.close.command == .closePanel)
        #expect(TopBarHeaderChrome.Control.close.identifier == "notch.close")
    }

    @Test func theSettingsCloseButtonStaysBelowTheNotchAndOnScreen() {
        let size = CGSize(width: 1080, height: 780)
        let tall = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let tallOrigin = SettingsWindowPlacement.origin(size: size, visible: tall, topOffset: 24, notchBand: 6)
        #expect(SettingsWindowPlacement.closeIsBelowNotch(
            origin: tallOrigin, height: size.height, visible: tall, topOffset: 24, notchBand: 6
        ))
        #expect(tallOrigin.y >= tall.minY)
        #expect(SettingsWindowPlacement.closeIsOnScreen(origin: tallOrigin, visible: tall))

        let short = CGRect(x: 0, y: 0, width: 1280, height: 700)
        let shortOrigin = SettingsWindowPlacement.origin(size: size, visible: short, topOffset: 0, notchBand: 6)
        #expect(SettingsWindowPlacement.closeIsBelowNotch(
            origin: shortOrigin, height: size.height, visible: short, topOffset: 0, notchBand: 6
        ))
        #expect(shortOrigin.y < short.minY)

        let narrow = CGRect(x: 100, y: 0, width: 800, height: 900)
        let narrowOrigin = SettingsWindowPlacement.origin(size: size, visible: narrow, topOffset: 0, notchBand: 6)
        #expect(narrowOrigin.x == narrow.minX)
        #expect(SettingsWindowPlacement.closeIsOnScreen(origin: narrowOrigin, visible: narrow))
    }
}
