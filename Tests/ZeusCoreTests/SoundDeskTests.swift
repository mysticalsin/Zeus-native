import Testing
@testable import ZeusCore

@Suite("Sound desk")
struct SoundDeskTests {
    private let music = SoundDesk.AppFact(id: "com.apple.Music", name: "Music", playing: true)
    private let safari = SoundDesk.AppFact(id: "com.apple.Safari", name: "Safari", playing: true)
    private let speakers = SoundDesk.RouteFact(uid: "speakers", name: "MacBook Speakers", isDefault: true)
    private let phones = SoundDesk.RouteFact(uid: "phones", name: "Headphones", isDefault: false)

    private func openDesk(_ apps: [SoundDesk.AppFact] = []) -> SoundDesk.State {
        var state = SoundDesk.State.closed()
        state = SoundDesk.reduce(state, .apps(apps)).0
        state = SoundDesk.reduce(state, .routes([speakers, phones])).0
        return SoundDesk.reduce(state, .opened).0
    }

    @Test func aClosedDeskRemembersVolumeAndAppliesItOnOpen() {
        var state = SoundDesk.State.closed()
        state = SoundDesk.reduce(state, .apps([music])).0
        let stored = SoundDesk.reduce(state, .setVolume(id: music.id, unit: 0.4))
        #expect(stored.1.isEmpty)
        #expect(stored.0.lanes[0].volume == 0.4)
        let opened = SoundDesk.reduce(stored.0, .opened)
        #expect(opened.0.open)
        #expect(opened.1 == [.applyGain(id: music.id, unit: 0.4)])
        let readout = SoundDeskReadout.make(opened.0)
        #expect(readout.visible)
        #expect(readout.title == "Sound")
        #expect(readout.rows.first { $0.id == "app:\(music.id)" }?.value == "40%")
    }

    @Test func volumeCanPassUnityAndMuteRemembersTheLevel() {
        var state = openDesk([music])
        let louder = SoundDesk.reduce(state, .setVolume(id: music.id, unit: 1.5))
        #expect(louder.0.lanes[0].volume == 1.5)
        #expect(louder.1 == [.applyGain(id: music.id, unit: 1.5)])
        let capped = SoundDesk.reduce(louder.0, .setVolume(id: music.id, unit: 9))
        #expect(capped.0.lanes[0].volume == SoundDesk.boostCeiling)
        #expect(SoundDesk.percent(of: SoundDesk.boostCeiling) == 200)
        let ignored = SoundDesk.reduce(capped.0, .setVolume(id: music.id, unit: .nan))
        #expect(ignored.0.lanes[0].volume == SoundDesk.boostCeiling)
        #expect(ignored.1.isEmpty)
        state = capped.0
        let muted = SoundDesk.reduce(state, .toggleMute(id: music.id))
        #expect(muted.0.lanes[0].muted)
        #expect(muted.0.lanes[0].volume == SoundDesk.boostCeiling)
        #expect(muted.1 == [.applyGain(id: music.id, unit: 0)])
        let restored = SoundDesk.reduce(muted.0, .toggleMute(id: music.id))
        #expect(!restored.0.lanes[0].muted)
        #expect(restored.1 == [.applyGain(id: music.id, unit: SoundDesk.boostCeiling)])
        let row = SoundDeskReadout.make(muted.0).rows.first { $0.id == "app:\(music.id)" }
        #expect(row?.value == "Muted")
        #expect(row?.accessibilityLabel == "Music, playing, muted, 200 percent remembered, output Default")
    }

    @Test func aPinnedAppStaysWhenItStopsPlaying() {
        var state = openDesk([safari, music])
        state = SoundDesk.reduce(state, .pin(id: safari.id)).0
        state = SoundDesk.reduce(state, .pin(id: music.id)).0
        state = SoundDesk.reduce(state, .movePinned(id: music.id, before: safari.id)).0
        #expect(state.lanes.map(\.id) == [music.id, safari.id])
        let left = SoundDesk.reduce(state, .apps([music]))
        #expect(left.1.isEmpty)
        #expect(left.0.lanes.map(\.id) == [music.id, safari.id])
        #expect(left.0.lanes.first { $0.id == safari.id }?.playing == false)
        #expect(left.0.lanes.first { $0.id == safari.id }?.pinned == true)
        let unpinned = SoundDesk.reduce(left.0, .unpin(id: safari.id))
        #expect(unpinned.0.lanes.map(\.id) == [music.id])
        let hidden = SoundDesk.reduce(SoundDesk.State.closed(hiding: ["com.zeus.app"]), .apps([
            SoundDesk.AppFact(id: "com.zeus.app", name: "Zeus", playing: true), music
        ]))
        #expect(hidden.0.lanes.map(\.id) == [music.id])
    }

    @Test func aMissingOutputFallsBackToTheDefault() {
        var state = openDesk([music])
        let chosen = SoundDesk.reduce(state, .chooseOutput(id: music.id, uid: phones.uid))
        #expect(chosen.0.lanes[0].outputUID == phones.uid)
        #expect(chosen.1 == [.routeApp(id: music.id, uid: phones.uid)])
        let unknown = SoundDesk.reduce(chosen.0, .chooseOutput(id: music.id, uid: "gone"))
        #expect(unknown.0 == chosen.0)
        #expect(unknown.1.isEmpty)
        let left = SoundDesk.reduce(chosen.0, .routes([speakers]))
        #expect(left.0.lanes[0].outputUID == nil)
        #expect(left.1 == [.routeApp(id: music.id, uid: nil)])
        let row = SoundDeskReadout.make(chosen.0).rows.first { $0.id == "app:\(music.id)" }
        #expect(row?.accessibilityLabel.contains("output Headphones") == true)
        state = SoundDesk.reduce(state, .closed).0
        let remembered = SoundDesk.reduce(state, .chooseOutput(id: music.id, uid: phones.uid))
        #expect(remembered.0.lanes[0].outputUID == phones.uid)
        #expect(remembered.1.isEmpty)
    }

    @Test func micMuteWithNothingToWriteStaysUnconfirmed() {
        var state = openDesk()
        state = SoundDesk.reduce(state, .mic(SoundDesk.MicFacts(hardware: .noSwitch))).0
        let asked = SoundDesk.reduce(state, .requestMicMute)
        #expect(asked.1.isEmpty)
        #expect(asked.0.micWord == .unconfirmed)
        let readout = SoundDeskReadout.make(asked.0)
        #expect(readout.warning == SoundDeskReadout.unconfirmedWarning)
        #expect(readout.rows[0].value == "Not confirmed")
        #expect(readout.rows[0].accessibilityLabel == "Microphone, not confirmed")
        let gainOnly = SoundDesk.reduce(asked.0, .mic(SoundDesk.MicFacts(hardware: .noSwitch, gainAdjustable: true, gain: 0)))
        #expect(gainOnly.0.micWord == .unconfirmed)
    }

    @Test func aMutedSwitchConfirmsOnlyWhenTheReadSaysMuted() {
        var state = openDesk()
        state = SoundDesk.reduce(state, .mic(SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0.5))).0
        let asked = SoundDesk.reduce(state, .requestMicMute)
        #expect(asked.1 == [.writeInputMute(true), .writeInputGain(0)])
        #expect(asked.0.micWord == .waiting)
        #expect(asked.0.heldGain == 0.5)
        let stillLoud = SoundDesk.reduce(asked.0, .mic(SoundDesk.MicFacts(hardware: .muted, gainAdjustable: true, gain: 0.5)))
        #expect(stillLoud.0.micWord == .waiting)
        let confirmed = SoundDesk.reduce(stillLoud.0, .mic(SoundDesk.MicFacts(hardware: .muted, gainAdjustable: true, gain: 0)))
        #expect(confirmed.0.micWord == .muted)
        #expect(SoundDeskReadout.make(confirmed.0).warning == nil)
        let slipped = SoundDesk.reduce(confirmed.0, .mic(SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0)))
        #expect(slipped.0.micWord == .waiting)
        let live = SoundDesk.reduce(confirmed.0, .requestMicLive)
        #expect(live.1 == [.writeInputMute(false), .writeInputGain(0.5)])
        #expect(live.0.micWord == .waiting)
        let back = SoundDesk.reduce(live.0, .mic(SoundDesk.MicFacts(hardware: .live, gainAdjustable: true, gain: 0.5)))
        #expect(back.0.micWord == .live)
        #expect(back.0.micIntent == .follow)
        #expect(back.0.heldGain == nil)
    }
}

@Suite("Headphone quiet")
struct HeadphoneQuietTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(HeadphoneQuiet.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(HeadphoneQuiet.blankScalars.count == 5)
        #expect(HeadphoneQuiet.blankScalars.contains(" "))
        #expect(HeadphoneQuiet.blankScalars.contains("\t"))
        #expect(HeadphoneQuiet.blankScalars.contains("\n"))
        #expect(HeadphoneQuiet.blankScalars.contains("\r"))
        #expect(HeadphoneQuiet.blankScalars.contains("\u{00A0}"))
        #expect(!HeadphoneQuiet.blankScalars.contains("\u{200B}"))
        #expect(!HeadphoneQuiet.blankScalars.contains("\u{000B}"))
        #expect(!HeadphoneQuiet.blankScalars.contains("\u{3000}"))
        #expect(HeadphoneQuiet.ceiling == 0.4)
    }

    @Test func trimmedTextKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(HeadphoneQuiet.trimmedText("\u{200B}") == "\u{200B}")
        #expect(HeadphoneQuiet.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(HeadphoneQuiet.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(HeadphoneQuiet.trimmedText("\u{200B}0.8") == "\u{200B}0.8")
        #expect(HeadphoneQuiet.trimmedText("0.8\u{200B}") == "0.8\u{200B}")
        #expect(HeadphoneQuiet.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(HeadphoneQuiet.trimmedText("") == "")
        #expect(HeadphoneQuiet.trimmedText("\u{000B}") == "\u{000B}")
        #expect(HeadphoneQuiet.trimmedText("\u{3000}") == "\u{3000}")
        #expect(HeadphoneQuiet.trimmedText(" \t0.8\r\n") == "0.8")
        #expect(HeadphoneQuiet.trimmedText("\u{00A0}0.8\u{00A0}") == "0.8")
        #expect(HeadphoneQuiet.trimmedText("0.8") == "0.8")
        #expect(HeadphoneQuiet.trimmedText("\n") == "")
        #expect(HeadphoneQuiet.trimmedText("\r") == "")
        #expect(HeadphoneQuiet.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(HeadphoneQuiet.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(HeadphoneQuiet.trimmedText("0.\n8") == "0.\n8")
        #expect(HeadphoneQuiet.trimmedText("\u{000B}0.8") == "\u{000B}0.8")
        #expect(HeadphoneQuiet.trimmedText("\u{3000}0.8") == "\u{3000}0.8")
    }

    @Test func headphonesAboveTheCeilingDropAndOtherRoutesStay() {
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "0.8")
            == .init(unit: 0.4, name: "Headphones"))
        #expect(HeadphoneQuiet.drop(symbol: " headphones ", name: " AirPods ", current: " 0.8 ")
            == .init(unit: 0.4, name: "AirPods"))
        #expect(HeadphoneQuiet.drop(symbol: "\u{00A0}airpods\u{00A0}", name: "\u{00A0}Max\u{00A0}", current: "\u{00A0}1\u{00A0}")
            == .init(unit: 0.4, name: "Max"))
        #expect(HeadphoneQuiet.drop(symbol: "airpodspro", name: "Pro", current: "1")
            == .init(unit: 0.4, name: "Pro"))
        #expect(HeadphoneQuiet.drop(symbol: "airpodsmax", name: "Max", current: "0.41")
            == .init(unit: 0.4, name: "Max"))
        #expect(HeadphoneQuiet.drop(symbol: "beats.headphones", name: "Beats", current: "0.9")
            == .init(unit: 0.4, name: "Beats"))
        #expect(HeadphoneQuiet.drop(symbol: "\u{200B}headphones", name: "Headphones", current: "0.8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "\u{200B}0.8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "0.8\u{200B}") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "\u{000B}0.8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "\u{3000}0.8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: " \u{200B}AirPods ", current: "0.8")
            == .init(unit: 0.4, name: "\u{200B}AirPods"))
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "\u{000B}USB\u{3000}", current: "0.8")
            == .init(unit: 0.4, name: "\u{000B}USB\u{3000}"))
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Air\nPods", current: "0.8")
            == .init(unit: 0.4, name: "Air\nPods"))
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: " \t\n\r\u{00A0}", current: "0.8")
            == .init(unit: 0.4, name: ""))
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "0.\n8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "0.4") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "0.2") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "1.2") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "headphones", name: "Headphones", current: "loud") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "speaker.wave.2", name: "MacBook Speakers", current: "0.8") == nil)
        #expect(HeadphoneQuiet.drop(symbol: "cable.connector", name: "USB", current: "0.8") == nil)
    }
}
