import Foundation
import Testing
@testable import ZeusCore

@Suite("Record monitor preview")
struct RecordlyMonitorPreviewTests {
    @Test func monitorClickShowsThatDisplaysLocalStill() {
        let shown = RecordlyMonitorPreview.decide(displayID: 7, count: 1, canChoose: true, isSelected: false)
        #expect(shown == .show(.init(displayID: 7, refreshStill: true)))
    }

    @Test func monitorClickWhileChoosingIsLockedShowsOnlyTheSelectedDisplay() {
        let blocked = RecordlyMonitorPreview.decide(displayID: 7, count: 1, canChoose: false, isSelected: false)
        #expect(blocked == .blocked)
        let selected = RecordlyMonitorPreview.decide(displayID: 4, count: 1, canChoose: false, isSelected: true)
        #expect(selected == .show(.init(displayID: 4, refreshStill: false)))
    }

    @Test func aDoubleClickIsNotTheMonitorPreviewRule() {
        let decision = RecordlyMonitorPreview.decide(displayID: 7, count: 2, canChoose: true, isSelected: true)
        #expect(decision == .pass)
        let none = RecordlyMonitorPreview.decide(displayID: 7, count: 0, canChoose: true, isSelected: false)
        #expect(none == .pass)
    }
}
