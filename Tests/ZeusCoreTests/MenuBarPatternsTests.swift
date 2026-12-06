import Testing
@testable import ZeusCore

@Suite("Menu bar patterns")
struct MenuBarPatternsTests {
    private let music = SoundDesk.Lane(id: "com.apple.Music", name: "Music", playing: true, volume: 2)
    private let safariLane = SoundDesk.Lane(id: "com.apple.Safari", name: "Safari", playing: true, volume: 1)
    private let mailLane = SoundDesk.Lane(id: "com.apple.Mail", name: "Mail", playing: true, volume: 0.5)
    private let zeusLane = SoundDesk.Lane(id: "app.zeus.mac", name: "ZEUS", playing: true, volume: 1)

    private func desk(open: Bool = true, lanes: [SoundDesk.Lane], word: SoundDesk.MicWord,
                      hiding: Set<String> = ["app.zeus.mac"]) -> SoundDesk.State {
        SoundDesk.State(open: open, lanes: lanes, routes: [],
                        mic: SoundDesk.MicFacts(hardware: .live, gain: 0), micIntent: .mute,
                        micWord: word, heldGain: nil, hiding: hiding)
    }

    @Test func anUnconfirmedMuteIsNotCalledMuted() {
        let face = MenuBarMixerPattern.face(desk(lanes: [music, zeusLane], word: .unconfirmed))
        #expect(MenuBarMixerPattern.appliesLevel == false)
        #expect(MenuBarMixerPattern.opensDevice == false)
        #expect(face.title == "Not confirmed · Music 200%")
        #expect(face.rows.map(\.id) == ["microphone", "app:com.apple.Music"])
        #expect(face.rows.map(\.value) == ["Not confirmed", "200%"])
        #expect(!face.rows.contains { $0.value == "Muted" })
        #expect(face.accessibilityLabel.contains("not confirmed"))
        #expect(face.accessibilityLabel.contains("Mute was not confirmed."))
        let zero = MenuBarMixerPattern.face(desk(
            lanes: [SoundDesk.Lane(id: "com.apple.Music", name: "Music", playing: true, volume: 0)],
            word: .live
        ))
        #expect(zero.title == "Music 0%")
        #expect(zero.rows[0].value == "Live")
        #expect(zero.rows[1].value == "0%")
    }

    @Test func theIconKeepsTwoMixerNames() {
        let face = MenuBarMixerPattern.face(desk(lanes: [mailLane, music, safariLane], word: .live))
        #expect(face.title == "Mail 50% · Music 200% · +1")
        #expect(face.rows.filter { $0.id.hasPrefix("app:") }.map(\.title) == ["Mail", "Music", "Safari"])
    }

    @Test func aClosedMixerDrawsNoRows() {
        let face = MenuBarMixerPattern.face(desk(open: false, lanes: [music], word: .muted))
        #expect(face.iconOnly)
        #expect(face.title == "")
        #expect(face.rows.isEmpty)
    }

    @Test func theMonitorRowsStayCpuMemoryAndBattery() {
        let reading = MenuBarReading(cpuPercent: 12.4)
        let face = MenuBarMonitorPattern.face(reading: reading, switches: .allOn)
        #expect(MenuBarMonitorPattern.drawsGraph == false)
        #expect(face.rows.map(\.id) == MenuBarMonitorPattern.meterIDs)
        #expect(face.rows.map(\.title) == ["CPU", "Memory", "Battery"])
        #expect(face.title == "12% · — · —")
        #expect(face.rows.map(\.value) == ["12%", "Unavailable", "No battery"])
        #expect(!face.rows.contains { ["gpu", "fan", "network", "temperature"].contains($0.id) })
        let missing = MenuBarMonitorPattern.face(reading: MenuBarReading(), switches: MenuBarMeterSwitches(cpu: true, memory: false, battery: false))
        #expect(missing.rows.first { $0.id == "cpu" }?.value == "Unavailable")
        #expect(missing.title == "—")
    }

    @Test func aHiddenAppIsNotASwitcherRow() {
        let safari = MenuBarAppRecord(id: "bundle:com.apple.Safari", name: "Safari", visible: true, front: true)
        let mail = MenuBarAppRecord(id: "bundle:com.apple.Mail", name: "Mail", visible: false, front: false)
        let face = MenuBarSwitcherPattern.face(apps: [mail, safari], enabled: true)
        #expect(MenuBarSwitcherPattern.capturesWindows == false)
        #expect(MenuBarSwitcherPattern.showsPreviews == false)
        #expect(face.title == "Safari")
        #expect(face.rows.map(\.id) == ["bundle:com.apple.Safari"])
        #expect(face.rows[0].value == "Front")
        let off = MenuBarSwitcherPattern.face(apps: [safari], enabled: false)
        #expect(off.iconOnly)
        #expect(off.rows.isEmpty)
    }

    @Test func aSecondIconIsRefused() {
        #expect(MenuBarShellPattern.accepts(.existing))
        #expect(!MenuBarShellPattern.accepts(.second))
        #expect(MenuBarShellPattern.usesExistingStatusItem)
        #expect(MenuBarShellPattern.admitsSecondIcon == false)
        #expect(MenuBarShellPattern.separateProgram == false)
        #expect(MenuBarShellPattern.includesSoftDigests == false)
        #expect(MenuBarPatternKind.allCases == [.mixer, .monitor, .switcher, .shell])
        #expect(MenuBarShellPattern.effect(of: .left) == .openZeusPanel)
        #expect(MenuBarShellPattern.effect(of: .right) == .showMenu)
    }

    @Test func theShellJoinsMixerMonitorAndSwitcher() {
        let mixer = MenuBarMixerPattern.face(desk(lanes: [music], word: .muted))
        let monitor = MenuBarMonitorPattern.face(reading: MenuBarReading(cpuPercent: 12.4), switches: .allOn)
        let safari = MenuBarAppRecord(id: "bundle:com.apple.Safari", name: "Safari", visible: true, front: true)
        let switcher = MenuBarSwitcherPattern.face(apps: [safari], enabled: true)
        let face = MenuBarShellPattern.compose(mixer: mixer, monitor: monitor, switcher: switcher, policy: .normal)
        #expect(face.kind == .shell)
        #expect(face.title == "Mic off · Music 200% · 12% · — · — · Safari")
        #expect(face.accessibilityLabel == "ZEUS, Microphone, muted, Music, playing, 200 percent, output Default, CPU 12 percent, memory unavailable, battery no battery, front app, Safari")
        #expect(face.rows.map(\.id).starts(with: ["microphone", "app:com.apple.Music", "cpu"]))
        #expect(face.rows.map(\.id).contains("bundle:com.apple.Safari"))
    }

    @Test func aQaStartupKeepsTheBareIcon() {
        let mixer = MenuBarMixerPattern.face(desk(lanes: [music], word: .muted))
        let monitor = MenuBarMonitorPattern.face(reading: MenuBarReading(cpuPercent: 50), switches: .allOn)
        let safari = MenuBarAppRecord(id: "bundle:com.apple.Safari", name: "Safari", visible: true, front: true)
        let switcher = MenuBarSwitcherPattern.face(apps: [safari], enabled: true)
        let qa = StartupPolicy(mode: .qa(root: "/tmp/zeus-qa-patterns"))
        #expect(MenuBarShellPattern.admits(.shell, in: qa))
        #expect(!MenuBarShellPattern.admits(.mixer, in: qa))
        #expect(!MenuBarShellPattern.admits(.monitor, in: qa))
        #expect(!MenuBarShellPattern.admits(.switcher, in: qa))
        let face = MenuBarShellPattern.compose(mixer: mixer, monitor: monitor, switcher: switcher, policy: qa)
        #expect(face.iconOnly)
        #expect(face.title == "")
        #expect(face.rows.isEmpty)
        #expect(face.accessibilityLabel == "ZEUS")
        let invalid = MenuBarShellPattern.compose(mixer: mixer, monitor: monitor, switcher: switcher,
                                                  policy: StartupPolicy(mode: .invalid(reason: "refused")))
        #expect(invalid == .quiet(.shell))
    }

    @Test func aDigestRowIsNotDrawn() {
        let hostile = MenuBarPatternFace(
            kind: .mixer,
            title: "Mic off",
            accessibilityLabel: "Microphone, muted",
            iconOnly: false,
            rows: [
                MenuBarPatternRow(id: "digest", title: "Digest", value: "On", enabled: true, accessibilityLabel: "Digest"),
                MenuBarPatternRow(id: "soft-digest", title: "Soft", value: "On", enabled: true, accessibilityLabel: "Soft"),
                MenuBarPatternRow(id: "microphone", title: "Microphone", value: "Muted", enabled: true, accessibilityLabel: "Microphone, muted"),
                MenuBarPatternRow(id: "zeus-desk", title: "Desk", value: "On", enabled: true, accessibilityLabel: "Desk"),
            ]
        )
        let face = MenuBarShellPattern.compose(mixer: hostile, monitor: .quiet(.monitor), switcher: .quiet(.switcher), policy: .normal)
        #expect(face.rows.map(\.id) == ["microphone"])
        #expect(face.title == "Mic off")
    }
}
