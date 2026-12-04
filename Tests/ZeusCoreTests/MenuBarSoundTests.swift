import Testing
@testable import ZeusCore

@Suite("Menu bar sound")
struct MenuBarSoundTests {
    private let music = MenuBarSoundApp(id: "com.apple.Music", name: "Music", playing: true)
    private let safari = MenuBarSoundApp(id: "com.apple.Safari", name: "Safari", playing: true)

    @Test func aMutedMicAndAPlayingAppShareTheZeusIcon() {
        let sample = MenuBarSoundSample(microphone: .muted, outputUnit: 0.4, outputMuted: false, apps: [music])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["Mic off", "40%", "Music"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.accessibilityLabel == "ZEUS, microphone muted, output 40 percent, Music playing")
        #expect(!readout.iconOnly)
        #expect(readout.rows.map(\.id) == ["microphone", "output", "app:com.apple.Music"])
        #expect(readout.rows.map(\.value) == ["Muted", "40%", "Playing"])
        #expect(readout.rows.allSatisfy { $0.enabled })
    }

    @Test func aLiveMicStaysOffTheIcon() {
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: 0.4, apps: [music])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["40%", "Music"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.accessibilityLabel == "ZEUS, output 40 percent, Music playing")
        #expect(readout.rows[0].value == "Live")
        #expect(readout.rows[0].accessibilityLabel == "Microphone, live")
    }

    @Test func noSwitchAndAnUnreadableMicStayOffTheIcon() {
        let quiet = MenuBarSoundSample(microphone: .noSwitch, outputUnit: 0.5)
        let unread = MenuBarSoundSample(microphone: .unreadable, outputUnit: nil)
        let noSwitch = MenuBarSoundReadout.make(sample: quiet, switches: .allOn)
        let unavailable = MenuBarSoundReadout.make(sample: unread, switches: .allOn)
        #expect(noSwitch.iconOnly)
        #expect(noSwitch.title == "")
        #expect(noSwitch.accessibilityLabel == "ZEUS")
        #expect(noSwitch.rows.map(\.value) == ["No mute switch", "50%", "None"])
        #expect(unavailable.iconOnly)
        #expect(unavailable.rows.map(\.value) == ["Unavailable", "Unavailable", "None"])
        #expect(unavailable.rows[2].accessibilityLabel == "No app is playing")
    }

    @Test func outputMuteIsItsOwnWord() {
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: 0.4, outputMuted: true, apps: [music, safari])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["Muted", "Music", "Safari"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.accessibilityLabel == "ZEUS, output muted, Music playing, Safari playing")
        #expect(readout.rows[1].value == "Muted")
        let alone = MenuBarSoundSample(microphone: .live, outputMuted: true)
        #expect(MenuBarSoundReadout.make(sample: alone, switches: .allOn).title == "Muted")
    }

    @Test func aSuppliedLevelReplacesTheSharedOutputPercent() {
        let loud = MenuBarSoundApp(id: "com.apple.Music", name: "Music", playing: true, level: 0.8)
        let quiet = MenuBarSoundApp(id: "com.apple.Safari", name: "Safari", playing: true, level: 0.2)
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: 0.4, apps: [quiet, loud])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["Music 80%", "Safari 20%"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.accessibilityLabel == "ZEUS, Music 80 percent, Safari 20 percent")
        #expect(readout.rows.map(\.value) == ["Live", "40%", "80%", "20%"])
        #expect(readout.rows.map(\.name) == ["Microphone", "Output", "Music", "Safari"])
    }

    @Test func theIconKeepsTwoNamesAndCountsTheRest() {
        let apps = ["Alpha", "Beta", "Gamma", "Delta"].map {
            MenuBarSoundApp(id: $0, name: $0, playing: true)
        }
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: 0.4, apps: apps.reversed())
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["40%", "Alpha", "Beta", "+2"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.accessibilityLabel == "ZEUS, output 40 percent, Alpha playing, Beta playing, and 2 more")
        #expect(readout.rows.filter { $0.id.hasPrefix("app:") }.map(\.name) == ["Alpha", "Beta", "Delta", "Gamma"])
    }

    @Test func namesAreShortOnTheIconAndWholeInTheRow() {
        let raw = "  A   Very\nLong Application Name  "
        let app = MenuBarSoundApp(id: "app.long", name: raw, playing: true)
        let readout = MenuBarSoundReadout.make(
            sample: MenuBarSoundSample(microphone: .live, outputUnit: nil, apps: [app]),
            switches: .allOn
        )
        #expect(readout.title == "A Very Long\u{2026}")
        #expect(readout.rows[2].name == "A Very Long Application Name")
        #expect(readout.accessibilityLabel == "ZEUS, A Very Long Application Name playing")
        let blank = MenuBarSoundApp(id: "blank", name: " \n\t ", playing: true)
        let unnamed = MenuBarSoundReadout.make(
            sample: MenuBarSoundSample(microphone: .live, apps: [blank]),
            switches: MenuBarSoundSwitches(microphone: false, apps: true)
        )
        #expect(unnamed.title == "App")
        #expect(unnamed.rows[2].name == "App")
    }

    @Test func zeusItselfStoppedAppsAndDuplicatesStayOut() {
        let stopped = MenuBarSoundApp(id: "stopped", name: "Stopped", playing: false)
        let first = MenuBarSoundApp(id: "same", name: "First", playing: true, level: nil)
        let second = MenuBarSoundApp(id: "same", name: "Second", playing: true, level: 0.5)
        let own = MenuBarSoundApp(id: "app.zeus.mac", name: "ZEUS", playing: true)
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: 0.2, apps: [own, stopped, first, second, music])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn, hiding: ["app.zeus.mac"])
        #expect(readout.title == ["Second 50%", "Music"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.rows.map(\.name) == ["Microphone", "Output", "Second", "Music"])
        let kept = MenuBarSoundApp(id: "same", name: "First", playing: true, level: 0.5)
        let later = MenuBarSoundApp(id: "same", name: "Second", playing: true, level: nil)
        let stable = MenuBarSoundReadout.make(
            sample: MenuBarSoundSample(microphone: .live, outputUnit: 0.2, apps: [kept, later]),
            switches: MenuBarSoundSwitches(microphone: false, apps: true)
        )
        #expect(stable.title == "First 50%")
    }

    @Test func eachLaneCanLeaveTheIcon() {
        let sample = MenuBarSoundSample(microphone: .muted, outputUnit: 0.4, outputMuted: true, apps: [music])
        let micOff = MenuBarSoundSwitches.allOn.setting(.microphone, on: false)
        let appsOff = MenuBarSoundSwitches.allOn.setting(.apps, on: false)
        let none = appsOff.setting(.microphone, on: false)
        #expect(MenuBarSoundReadout.make(sample: sample, switches: micOff).title == ["Muted", "Music"].joined(separator: MenuBarSound.titleSeparator))
        #expect(MenuBarSoundReadout.make(sample: sample, switches: appsOff).title == "Mic off")
        let hidden = MenuBarSoundReadout.make(sample: sample, switches: none)
        #expect(hidden.iconOnly)
        #expect(hidden.title == "")
        #expect(hidden.accessibilityLabel == "ZEUS")
        #expect(hidden.rows.map(\.value) == ["Off", "Off", "Off"])
        #expect(hidden.rows.allSatisfy { !$0.enabled })
        #expect(MenuBarSoundSwitches.allOn.microphone)
        #expect(MenuBarSoundSwitches.allOn.apps)
    }

    @Test func aMissingStoredChoiceStaysOff() {
        #expect(MenuBarSoundSwitches.resolved(microphone: nil, apps: nil) == .allOff)
        let stored = MenuBarSoundSwitches.resolved(microphone: true, apps: nil)
        #expect(stored == MenuBarSoundSwitches(microphone: true, apps: false))
        #expect(MenuBarSoundLane.microphone.storageKey == "sound.menuBar.microphone")
        #expect(MenuBarSoundLane.apps.storageKey == "sound.menuBar.apps")
    }

    @Test func wildLevelsStayHonest() {
        let wild = MenuBarSoundApp(id: "wild", name: "Wild", playing: true, level: .nan)
        let high = MenuBarSoundApp(id: "high", name: "High", playing: true, level: 1.4)
        let sample = MenuBarSoundSample(microphone: .live, outputUnit: .infinity, apps: [wild, high])
        let readout = MenuBarSoundReadout.make(sample: sample, switches: .allOn)
        #expect(readout.title == ["High 100%", "Wild"].joined(separator: MenuBarSound.titleSeparator))
        #expect(readout.rows[1].value == "Unavailable")
        let low = MenuBarSoundSample(microphone: .live, outputUnit: -0.2, apps: [music])
        #expect(MenuBarSoundReadout.make(sample: low, switches: .allOn).title == ["0%", "Music"].joined(separator: MenuBarSound.titleSeparator))
        #expect(MenuBarSoundReadout.percent(of: 0.406) == 41)
        #expect(MenuBarSoundReadout.percent(of: nil) == nil)
    }

    @Test func anEmptyIdentifierIsDropped() {
        let blank = MenuBarSoundApp(id: "  ", name: "Nope", playing: true)
        let readout = MenuBarSoundReadout.make(
            sample: MenuBarSoundSample(microphone: .muted, apps: [blank]),
            switches: .allOn
        )
        #expect(readout.title == "Mic off")
        #expect(readout.rows.map(\.id) == ["microphone", "output", "apps"])
    }

    @Test func theRefreshStaysOffTheDisplayLink() {
        #expect(MenuBarSound.refreshInterval == 2)
        #expect(MenuBarSound.maxAppsInTitle == 2)
    }

    @Test func qaKeepsTheBareStatusItem() {
        #expect(StartupPolicy.qaAllowed == [.statusItem])
        #expect(!StartupPolicy.qaAllowed.contains(.menuBarSound))
        let policy = StartupPolicy(mode: .qa(root: "/private/tmp/zeus-qa-sound"))
        #expect(!policy.allows(.menuBarSound))
        #expect(policy.allows(.statusItem))
        #expect(StartupPolicy.normal.allows(.menuBarSound))
    }
}
