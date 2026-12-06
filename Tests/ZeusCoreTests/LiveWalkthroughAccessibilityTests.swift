import Testing
@testable import ZeusCore

@Suite struct LiveWalkthroughAccessibilityTests {
    private func armed() -> LiveWalkthroughAccessibility {
        var gate = LiveWalkthroughAccessibility()
        gate.arm(.init(stepID: "share", elementID: "s3:e7", generation: "g1"))
        return gate
    }

    @Test func accessibilityActivationAdvancesOnce() {
        var idle = LiveWalkthroughAccessibility()
        let before = idle.decide(.accessibility(elementID: "s3:e7", name: "AXValueChanged", generation: "g1"))
        #expect(before == .stay)
        var gate = armed()
        let first = gate.decide(.accessibility(elementID: "s3:e7", name: "AXValueChanged", generation: "g1"))
        let second = gate.decide(.accessibility(elementID: "s3:e7", name: "AXSelectedChildrenChanged", generation: "g1"))
        #expect(first == .advance(stepID: "share", generation: "g1"))
        #expect(second == .stay)
    }

    @Test func aLateGenerationDoesNotAdvanceTheNextStep() {
        var gate = armed()
        let first = gate.decide(.accessibility(elementID: "s3:e7", name: "AXMenuItemSelected", generation: "g1"))
        gate.arm(.init(stepID: "send", elementID: "s3:e9", generation: "g2"))
        let late = gate.decide(.accessibility(elementID: "s3:e7", name: "AXValueChanged", generation: "g1"))
        let next = gate.decide(.accessibility(elementID: "s3:e9", name: "AXValueChanged", generation: "g2"))
        let again = gate.decide(.accessibility(elementID: "s3:e9", name: "AXSelectedRowsChanged", generation: "g2"))
        #expect(first == .advance(stepID: "share", generation: "g1"))
        #expect(late == .stay)
        #expect(next == .advance(stepID: "send", generation: "g2"))
        #expect(again == .stay)
    }

    @Test func aPointerFocusMoveOrOtherElementDoesNotAdvance() {
        var gate = armed()
        let pointer = gate.decide(.pointer(generation: "g1"))
        let focus = gate.decide(.accessibility(elementID: "s3:e7", name: "AXFocusedUIElementChanged", generation: "g1"))
        let moved = gate.decide(.accessibility(elementID: "s3:e7", name: "AXMoved", generation: "g1"))
        let other = gate.decide(.accessibility(elementID: "s3:e8", name: "AXValueChanged", generation: "g1"))
        let destroyed = gate.decide(.accessibility(elementID: "s3:e7", name: "AXUIElementDestroyed", generation: "g1"))
        let real = gate.decide(.accessibility(elementID: "s3:e7", name: "AXSelectedRowsChanged", generation: "g1"))
        let replay = gate.decide(.accessibility(elementID: "s3:e7", name: "AXSelectedRowsChanged", generation: "g1"))
        #expect(pointer == .stay)
        #expect(focus == .stay)
        #expect(moved == .stay)
        #expect(other == .stay)
        #expect(destroyed == .stay)
        #expect(real == .advance(stepID: "share", generation: "g1"))
        #expect(replay == .stay)
    }
}
