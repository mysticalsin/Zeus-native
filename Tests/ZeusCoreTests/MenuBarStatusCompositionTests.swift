import Testing
@testable import ZeusCore

@Suite("MenuBarStatusComposition")
struct MenuBarStatusCompositionTests {
    @Test func emptyContributionsStayIconOnly() {
        let composed = MenuBarStatusComposition.compose([:])
        #expect(composed.iconOnly)
        #expect(composed.title.isEmpty)
        #expect(composed.accessibilityLabel == "Zeus")
        #expect(!composed.prefersMonospacedDigits)
    }

    @Test func multipleSlotsComposeInDeterministicOrderWithoutClobbering() {
        var slots: [MenuBarStatusSlot: MenuBarStatusContribution] = [
            .appSwitcher: MenuBarStatusContribution(title: "Safari", accessibilityLabel: "Front app Safari"),
            .sound: MenuBarStatusContribution(title: "Mic muted", accessibilityLabel: "Microphone muted", prefersMonospacedDigits: true),
            .brightness: MenuBarStatusContribution(title: "65%", accessibilityLabel: "Brightness 65 percent"),
            .focus: MenuBarStatusContribution(title: "Work", accessibilityLabel: "Focus Work"),
        ]
        let composed = MenuBarStatusComposition.compose(slots)
        #expect(!composed.iconOnly)
        #expect(composed.title == "Mic muted · Work · 65% · Safari")
        #expect(composed.accessibilityLabel == "Microphone muted, Focus Work, Brightness 65 percent, Front app Safari")
        #expect(composed.prefersMonospacedDigits)

        // Removing one slot keeps every other active slot intact.
        slots.removeValue(forKey: .sound)
        let afterRemove = MenuBarStatusComposition.compose(slots)
        #expect(!afterRemove.iconOnly)
        #expect(afterRemove.title == "Work · 65% · Safari")
        #expect(!afterRemove.prefersMonospacedDigits)
    }

    @Test func whitespaceOnlyTitleIsIgnored() {
        let composed = MenuBarStatusComposition.compose([
            .nightShift: MenuBarStatusContribution(title: "   ", accessibilityLabel: "Night Shift"),
            .trueTone: MenuBarStatusContribution(title: "True Tone", accessibilityLabel: "True Tone on"),
        ])
        #expect(!composed.iconOnly)
        #expect(composed.title == "True Tone")
        #expect(composed.accessibilityLabel == "True Tone on")
    }
}
