import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Record used to pick the main display without a click. Switching away from Display and back,
/// or starting with no selection, must restore that auto-select instead of demanding an explicit pick.
@MainActor
@Suite("Recordly default display source", .serialized)
struct RecordlyDefaultSourceTests {
    @Test func switchingBackToDisplayReselectsWithoutAClick() {
        let controller = RecordlySnapshotFixtures.controller(
            displays: [RecordlySnapshotFixtures.builtIn, RecordlySnapshotFixtures.external],
            granted: true,
            state: .idle
        )
        #expect(controller.canStart)
        controller.selectSourceKind(.window)
        #expect(!controller.canStart)
        controller.selectSourceKind(.display)
        #expect(controller.canStart)
        #expect(controller.selectionIntent != nil)
    }

    @Test func ensureDefaultDisplaySourceRestoresAClearedPick() {
        let controller = RecordlySnapshotFixtures.controller(
            displays: [RecordlySnapshotFixtures.builtIn],
            granted: true,
            state: .idle
        )
        #expect(controller.canStart)
        controller.selectSourceKind(.window)
        #expect(!controller.canStart)
        #expect(controller.ensureDefaultDisplaySource())
        #expect(controller.canStart)
        if case .display(let id)? = controller.selectionIntent {
            #expect(id == RecordlySnapshotFixtures.builtIn.id)
        } else {
            Issue.record("expected a display selection after ensureDefaultDisplaySource")
        }
    }
}
