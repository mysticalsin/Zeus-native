import Testing
@testable import ZeusCore

@Suite("Display desk")
struct DisplayDeskTests {
    private func frame(x: Double, y: Double = 0, width: Double = 100, height: Double = 80) -> DisplayDesk.Frame {
        DisplayDesk.Frame(x: x, y: y, width: width, height: height)
    }

    private func fact(_ id: String, name: String = "Desk", x: Double = 0, y: Double = 0, width: Double = 100,
                      height: Double = 80, builtIn: Bool = false, main: Bool = false,
                      hardware: Double? = nil) -> DisplayDesk.Fact {
        DisplayDesk.Fact(id: id, name: name, frame: frame(x: x, y: y, width: width, height: height),
                         builtIn: builtIn, main: main, hardware: hardware)
    }

    private func reduce(_ state: DisplayDesk.State, _ event: DisplayDesk.Event) -> (DisplayDesk.State, [DisplayDesk.Effect]) {
        DisplayDesk.reduce(state, event)
    }

    @Test func aClosedDeskRemembersALevelAndAppliesItOnOpen() {
        var state = DisplayDesk.State.closed()
        var effects: [DisplayDesk.Effect] = []
        (state, effects) = reduce(state, .displays([fact("built-in", name: "Built-in", builtIn: true, hardware: 0.5)]))
        #expect(effects.isEmpty)
        #expect(state.panels.map(\.id) == ["built-in"])
        #expect(state.panels[0].main)
        #expect(state.panels[0].asked == nil)
        (state, effects) = reduce(state, .setHardware(id: "built-in", unit: 0.25))
        #expect(effects.isEmpty)
        #expect(!state.open)
        #expect(state.panels[0].asked == 0.25)
        #expect(state.panels[0].reported == 0.5)
        (state, effects) = reduce(state, .opened)
        #expect(state.open)
        #expect(effects == [.writeHardware(id: "built-in", unit: 0.25)])
        (state, effects) = reduce(state, .setHardware(id: "built-in", unit: 0.25))
        #expect(effects.isEmpty)
        let rows = DisplayDesk.Readout.make(state.panels)
        #expect(rows.map(\.level) == ["25%"])
        #expect(rows.map(\.shade) == [""])
        #expect(rows.map(\.accessibilityLabel) == ["Built-in, 25 percent, main display"])
    }

    @Test func shadeIsExtraDimmingAndDoesNotChangeTheHardwareLevel() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([fact("desk", hardware: 1)]))
        (state, _) = reduce(state, .setHardware(id: "desk", unit: 1))
        (state, _) = reduce(state, .setShade(id: "desk", unit: 0.25))
        #expect(state.panels[0].asked == 1)
        #expect(state.panels[0].shade == 0.25)
        var effects: [DisplayDesk.Effect] = []
        (state, effects) = reduce(state, .opened)
        #expect(effects == [
            .writeHardware(id: "desk", unit: 1),
            .writeShade(id: "desk", unit: 0.25),
        ])
        (state, effects) = reduce(state, .setShade(id: "desk", unit: 0))
        #expect(effects == [.writeShade(id: "desk", unit: 0)])
        #expect(state.panels[0].asked == 1)
        #expect(state.panels[0].shade == 0)
        let row = DisplayDesk.Readout.make(state.panels)[0]
        #expect(row.level == "100%")
        #expect(row.shade == "")
        #expect(row.accessibilityLabel == "Desk, 100 percent, main display")
    }

    @Test func aMissingDisplayRefusesTheWrite() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([fact("desk")]))
        (state, _) = reduce(state, .opened)
        let before = state
        let missingHardware = reduce(state, .setHardware(id: "other", unit: 0.5))
        let missingShade = reduce(state, .setShade(id: " ", unit: 0.5))
        #expect(missingHardware.0 == before)
        #expect(missingHardware.1.isEmpty)
        #expect(missingShade.0 == before)
        #expect(missingShade.1.isEmpty)
    }

    @Test func aLevelOutsideZeroToOneIsRefused() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([fact("desk", hardware: .nan)]))
        #expect(state.panels[0].reported == nil)
        (state, _) = reduce(state, .opened)
        let before = state
        for unit in [Double.nan, Double.infinity, -0.01, 1.01] {
            let hardware = reduce(before, .setHardware(id: "desk", unit: unit))
            let shade = reduce(before, .setShade(id: "desk", unit: unit))
            #expect(hardware.0 == before)
            #expect(hardware.1.isEmpty)
            #expect(shade.0 == before)
            #expect(shade.1.isEmpty)
        }
        let rows = DisplayDesk.Readout.make(state.panels)
        #expect(rows[0].level == "Unread")
        #expect(rows[0].accessibilityLabel == "Desk, brightness unread, main display")
    }

    @Test func panelsOrderLeftToRightAndKeepOneMain() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([
            fact("right", name: "Right", x: 200, main: true),
            fact("left", name: " \u{200B}Left ", x: 0, main: true, hardware: 0.5),
            fact("left", name: "Dropped", x: 10),
            fact("flat", name: "   ", x: 50, width: 0),
            fact("  ", name: "Blank"),
        ]))
        #expect(state.panels.map(\.id) == ["left", "right"])
        #expect(state.panels.map(\.name) == ["\u{200B}Left", "Right"])
        #expect(state.panels.map(\.main) == [true, false])
        #expect(state.panels[0].reported == 0.5)
        (state, _) = reduce(state, .displays([
            fact("east", x: 300),
            fact("west", x: 10, y: 20),
            fact("west-high", x: 10, y: 0),
        ]))
        #expect(state.panels.map(\.id) == ["west-high", "west", "east"])
        #expect(state.panels.map(\.main) == [true, false, false])
        #expect(state.panels.map(\.name) == ["Desk", "Desk", "Desk"])
    }

    @Test func aDisplayThatLeavesDropsItsAsk() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([
            fact("stay", x: 0, hardware: 0.75),
            fact("gone", x: 100),
        ]))
        (state, _) = reduce(state, .setHardware(id: "gone", unit: 0.25))
        (state, _) = reduce(state, .setShade(id: "stay", unit: 0.5))
        (state, _) = reduce(state, .displays([fact("stay", name: "Stays", x: 0, hardware: 1)]))
        #expect(state.panels.map(\.id) == ["stay"])
        #expect(state.panels[0].name == "Stays")
        #expect(state.panels[0].asked == nil)
        #expect(state.panels[0].shade == 0.5)
        #expect(state.panels[0].reported == 1)
        var effects: [DisplayDesk.Effect] = []
        (state, effects) = reduce(state, .opened)
        #expect(effects == [.writeShade(id: "stay", unit: 0.5)])
        let row = DisplayDesk.Readout.make(state.panels)[0]
        #expect(row.level == "100%")
        #expect(row.shade == "Shade 50%")
        #expect(row.accessibilityLabel == "Stays, 100 percent, shade 50 percent, main display")
    }

    @Test func theSmallerDisplayOwnsASharedPoint() {
        var state = DisplayDesk.State.closed()
        (state, _) = reduce(state, .displays([
            fact("wide", x: 0, width: 200, height: 100),
            fact("nest", x: 10, y: 10, width: 20, height: 20),
            fact("same", x: 10, y: 10, width: 20, height: 20),
        ]))
        #expect(DisplayDesk.hit(state.panels, x: 15, y: 15) == "nest")
        #expect(DisplayDesk.hit(state.panels, x: 150, y: 10) == "wide")
        #expect(DisplayDesk.hit(state.panels, x: 200, y: 0) == nil)
        #expect(DisplayDesk.hit(state.panels, x: 0, y: 0) == "wide")
        #expect(DisplayDesk.hit(state.panels, x: .nan, y: 0) == nil)
        #expect(DisplayDesk.hit([], x: 0, y: 0) == nil)
    }
}
