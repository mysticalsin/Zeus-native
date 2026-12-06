import Foundation
import Testing
@testable import ZeusCore

@Suite("Menu bar patterns")
struct MenuBarPatternsTests {
    private let music = MenuBarPatterns.Mixer.App(id: "music", name: "Music", playing: true)
    private let safari = MenuBarPatterns.Mixer.App(id: "safari", name: "Safari", playing: true)
    private let speakers = MenuBarPatterns.Mixer.Route(uid: "speakers", name: "Mac speakers", kind: .speakers, isDefault: true)
    private let phones = MenuBarPatterns.Mixer.Route(uid: "phones", name: "Headphones", kind: .headphones, isDefault: false)

    private func installed(_ kinds: MenuBarPatterns.Kind...) -> MenuBarPatterns.Desk {
        kinds.reduce(MenuBarPatterns.Desk()) { desk, kind in
            MenuBarPatterns.reduce(desk, .install(kind)).0
        }
    }

    @Test func theDeskAddsNoMenuBarIcon() {
        #expect(MenuBarPatterns.statusItemCount == 0)
        #expect(MenuBarPatterns.admitsSecondIcon == false)
        #expect(MenuBarPatterns.separateProgram == false)
        #expect(MenuBarPatterns.opensDevice == false)
        #expect(MenuBarPatterns.samplesMachine == false)
        #expect(MenuBarPatterns.capturesPixels == false)
        #expect(MenuBarPatterns.perAppLevelNeedsProcessTap)
        let homes = MenuBarPatterns.Kind.allCases.map(\.home)
        #expect(homes == ["Music notch", "Machine tab", "Existing app list", "Shelf tab", "Notch sections", "Record"])
        #expect(MenuBarPatterns.Kind.allCases.map(\.settingID) == [
            "menuPattern.mixer", "menuPattern.monitor", "menuPattern.switcher",
            "menuPattern.shelf", "menuPattern.island", "menuPattern.capture",
        ])
        #expect(MenuBarPatterns.installed(stored: [:]).isEmpty)
        #expect(MenuBarPatterns.installed(stored: [.mixer: true, .shelf: false]) == [.mixer])
        let hidden = MenuBarPatterns.readouts(MenuBarPatterns.Desk())
        #expect(hidden.allSatisfy { !$0.visible && $0.note == "Not installed." && $0.rows.isEmpty })
    }

    @Test func softDigestsStayVoid() {
        #expect(MenuBarPatterns.includesSoftDigests == false)
        #expect(MenuBarPatterns.Kind.allCases.map(\.rawValue) == ["mixer", "monitor", "switcher", "shelf", "island", "capture"])
        let desk = installed(.mixer, .monitor, .switcher, .shelf, .island, .capture)
        let titles = MenuBarPatterns.readouts(desk).map(\.title)
        #expect(titles == ["Mixer", "Monitor", "Switcher", "Shelf", "Island", "Capture"])
        #expect(titles.allSatisfy { !$0.lowercased().contains("digest") })
    }

    @Test func removingAPatternHidesItAndKeepsTheLevel() {
        var desk = installed(.mixer)
        desk = MenuBarPatterns.reduce(desk, .mixerApps([music])).0
        desk = MenuBarPatterns.reduce(desk, .mixerSetVolume(id: music.id, unit: 1.6)).0
        #expect(desk.mixer.lanes[0].volume == 1.6)
        let removed = MenuBarPatterns.reduce(desk, .remove(.mixer))
        #expect(removed.1.isEmpty)
        #expect(!removed.0.shows(.mixer))
        #expect(removed.0.mixer.lanes[0].volume == 1.6)
        let ignored = MenuBarPatterns.reduce(removed.0, .mixerSetVolume(id: music.id, unit: 0.2))
        #expect(ignored.0.mixer.lanes[0].volume == 1.6)
        #expect(ignored.1.isEmpty)
        let back = MenuBarPatterns.reduce(removed.0, .install(.mixer)).0
        #expect(back.mixer.lanes[0].volume == 1.6)
        let readout = MenuBarPatterns.readouts(MenuBarPatterns.reduce(back, .mixerOpened).0).first { $0.id == .mixer }
        #expect(readout?.visible == true)
        #expect(readout?.rows.first { $0.id == "lane:music" }?.value == "160%")
    }

    @Test func aClosedMixerStoresTheLevelWithoutWriting() {
        var desk = installed(.mixer)
        desk = MenuBarPatterns.reduce(desk, .mixerApps([music])).0
        let stored = MenuBarPatterns.reduce(desk, .mixerSetVolume(id: music.id, unit: 1.6))
        #expect(stored.1.isEmpty)
        #expect(stored.0.mixer.open == false)
        #expect(stored.0.mixer.lanes[0].volume == 1.6)
        let opened = MenuBarPatterns.reduce(stored.0, .mixerOpened)
        #expect(opened.1 == [.applyLaneGain(id: music.id, unit: 1.6)])
        let closed = MenuBarPatterns.reduce(opened.0, .mixerToggleMute(id: music.id))
        #expect(closed.0.mixer.open)
        let shut = MenuBarPatterns.reduce(opened.0, .mixerClosed).0
        let muted = MenuBarPatterns.reduce(shut, .mixerToggleMute(id: music.id))
        #expect(muted.1.isEmpty)
        #expect(muted.0.mixer.lanes[0].muted)
        #expect(muted.0.mixer.lanes[0].volume == 1.6)
    }

    @Test func mixerVolumePassesUnityAndMuteRemembersIt() {
        var desk = installed(.mixer)
        desk = MenuBarPatterns.reduce(desk, .mixerApps([music])).0
        desk = MenuBarPatterns.reduce(desk, .mixerOpened).0
        let louder = MenuBarPatterns.reduce(desk, .mixerSetVolume(id: music.id, unit: 1.5))
        #expect(louder.0.mixer.lanes[0].volume == 1.5)
        #expect(louder.1 == [.applyLaneGain(id: music.id, unit: 1.5)])
        let capped = MenuBarPatterns.reduce(louder.0, .mixerSetVolume(id: music.id, unit: 9))
        #expect(capped.0.mixer.lanes[0].volume == MenuBarPatterns.Mixer.boostCeiling)
        let ignored = MenuBarPatterns.reduce(capped.0, .mixerSetVolume(id: music.id, unit: .nan))
        #expect(ignored.0.mixer.lanes[0].volume == MenuBarPatterns.Mixer.boostCeiling)
        #expect(ignored.1.isEmpty)
        let muted = MenuBarPatterns.reduce(capped.0, .mixerToggleMute(id: music.id))
        #expect(muted.0.mixer.lanes[0].muted)
        #expect(muted.0.mixer.lanes[0].volume == MenuBarPatterns.Mixer.boostCeiling)
        #expect(muted.1 == [.applyLaneGain(id: music.id, unit: 0)])
        let restored = MenuBarPatterns.reduce(muted.0, .mixerToggleMute(id: music.id))
        #expect(!restored.0.mixer.lanes[0].muted)
        #expect(restored.1 == [.applyLaneGain(id: music.id, unit: MenuBarPatterns.Mixer.boostCeiling)])
    }

    @Test func aMutedSwitchConfirmsOnlyWhenTheReadSaysMuted() {
        let desk = installed(.mixer)
        let follow = MenuBarPatterns.reduce(desk, .mixerAskMic(.follow))
        #expect(follow.1.isEmpty)
        let asked = MenuBarPatterns.reduce(desk, .mixerAskMic(.mute))
        #expect(asked.1 == [.writeMic(.mute)])
        #expect(asked.0.mixer.micWord == .waiting)
        let quiet = MenuBarPatterns.reduce(asked.0, .mixerMic(.init(hardware: .live, gain: 0)))
        #expect(quiet.0.mixer.micGain == 0)
        #expect(quiet.0.mixer.micWord == .unconfirmed)
        #expect(quiet.1.isEmpty)
        let shown = MenuBarPatterns.readouts(MenuBarPatterns.reduce(quiet.0, .mixerOpened).0)
            .first { $0.id == .mixer }?.rows.first { $0.id == "mic" }
        #expect(shown?.value == "Unconfirmed")
        let noSwitch = MenuBarPatterns.reduce(asked.0, .mixerMic(.init(hardware: .noSwitch, gain: 0)))
        #expect(noSwitch.0.mixer.micWord == .unconfirmed)
        let confirmed = MenuBarPatterns.reduce(asked.0, .mixerMic(.init(hardware: .muted, gain: 0)))
        #expect(confirmed.0.mixer.micWord == .muted)
        let row = MenuBarPatterns.readouts(MenuBarPatterns.reduce(confirmed.0, .mixerOpened).0)
            .first { $0.id == .mixer }?.rows.first { $0.id == "mic" }
        #expect(row?.value == "Muted")
        #expect(row?.accessibilityLabel == "Microphone, Muted")
        let liveAsk = MenuBarPatterns.reduce(desk, .mixerAskMic(.live))
        let denied = MenuBarPatterns.reduce(liveAsk.0, .mixerMic(.init(hardware: .muted, gain: 1)))
        #expect(denied.0.mixer.micWord == .unconfirmed)
        let heard = MenuBarPatterns.reduce(liveAsk.0, .mixerMic(.init(hardware: .live, gain: 1)))
        #expect(heard.0.mixer.micWord == .live)
    }

    @Test func headphonesLeavingLowersSpeakersOnce() {
        var desk = installed(.mixer)
        desk = MenuBarPatterns.reduce(desk, .mixerApps([music])).0
        desk = MenuBarPatterns.reduce(desk, .mixerQuietOnUnplug(true)).0
        var phonesFirst = phones
        phonesFirst.isDefault = true
        var speakersSecond = speakers
        speakersSecond.isDefault = false
        let plugged = MenuBarPatterns.reduce(desk, .mixerRoutes([phonesFirst, speakersSecond]))
        #expect(plugged.1.isEmpty)
        #expect(plugged.0.mixer.previousDefaultKind == .headphones)
        phonesFirst.isDefault = false
        speakersSecond.isDefault = true
        let left = MenuBarPatterns.reduce(plugged.0, .mixerRoutes([phonesFirst, speakersSecond]))
        #expect(left.1 == [.lowerSpeakers(ceiling: MenuBarPatterns.Mixer.quietCeiling)])
        let again = MenuBarPatterns.reduce(left.0, .mixerRoutes([phonesFirst, speakersSecond]))
        #expect(again.1.isEmpty)

        var quietOff = installed(.mixer)
        quietOff = MenuBarPatterns.reduce(quietOff, .mixerRoutes([phones, speakers])).0
        phonesFirst.isDefault = true
        speakersSecond.isDefault = false
        quietOff = MenuBarPatterns.reduce(quietOff, .mixerRoutes([phonesFirst, speakersSecond])).0
        quietOff = MenuBarPatterns.reduce(quietOff, .mixerQuietOnUnplug(false)).0
        phonesFirst.isDefault = false
        speakersSecond.isDefault = true
        let stayed = MenuBarPatterns.reduce(quietOff, .mixerRoutes([phonesFirst, speakersSecond]))
        #expect(stayed.1.isEmpty)

        var both = speakers
        both.isDefault = true
        var also = phones
        also.isDefault = true
        let oneDefault = MenuBarPatterns.reduce(installed(.mixer), .mixerRoutes([both, also]))
        #expect(oneDefault.0.mixer.routes.map(\.isDefault) == [true, false])
        #expect(oneDefault.0.mixer.previousDefaultKind == .speakers)

        var remembered = installed(.mixer)
        remembered = MenuBarPatterns.reduce(remembered, .mixerApps([music])).0
        remembered = MenuBarPatterns.reduce(remembered, .mixerRoutes([speakers, phones])).0
        remembered = MenuBarPatterns.reduce(remembered, .mixerChooseOutput(id: music.id, uid: phones.uid)).0
        #expect(remembered.mixer.lanes[0].outputUID == phones.uid)
        let opened = MenuBarPatterns.reduce(remembered, .mixerOpened).0
        let unknown = MenuBarPatterns.reduce(opened, .mixerChooseOutput(id: music.id, uid: "missing"))
        #expect(unknown.0.mixer.lanes[0].outputUID == nil)
        #expect(unknown.1 == [.routeLane(id: music.id, uid: nil)])
        let missing = MenuBarPatterns.reduce(remembered, .mixerRoutes([speakers]))
        #expect(missing.0.mixer.lanes[0].outputUID == nil)
        #expect(missing.1 == [.routeLane(id: music.id, uid: nil)])
    }

    @Test func aPinnedLaneStaysWhenTheAppStops() {
        var desk = installed(.mixer)
        desk = MenuBarPatterns.reduce(desk, .mixerApps([safari, music])).0
        desk = MenuBarPatterns.reduce(desk, .mixerPin(id: safari.id)).0
        let left = MenuBarPatterns.reduce(desk, .mixerApps([music]))
        #expect(left.0.mixer.lanes.map(\.id) == [safari.id, music.id])
        #expect(left.0.mixer.lanes[0].playing == false)
        #expect(left.0.mixer.lanes[0].pinned)
        let unpinned = MenuBarPatterns.reduce(left.0, .mixerUnpin(id: safari.id))
        #expect(unpinned.0.mixer.lanes.map(\.id) == [music.id])
        var hidden = installed(.mixer)
        hidden.mixer.hiding = [safari.id]
        hidden = MenuBarPatterns.reduce(hidden, .mixerApps([safari, music])).0
        #expect(hidden.mixer.lanes.map(\.id) == [music.id])
    }

    @Test func monitorStaysThreeRowsUntilExtrasAreOn() {
        var desk = installed(.monitor)
        let bare = MenuBarPatterns.readouts(desk).first { $0.id == .monitor }
        #expect(bare?.rows.map(\.id) == ["cpu", "memory", "battery"])
        #expect(bare?.rows.allSatisfy { $0.value == "Unavailable" } == true)
        let sample = MenuBarPatterns.Monitor.Sample(cpuPercent: 12, memoryPercent: 40, batteryPercent: 80,
                                                    gpuPercent: 55, temperatureCelsius: 71, fanRPM: 1800,
                                                    downBytesPerSec: 10, upBytesPerSec: 4)
        desk = MenuBarPatterns.reduce(desk, .monitorSample(sample, at: Date(timeIntervalSince1970: 1))).0
        let plain = MenuBarPatterns.readouts(desk).first { $0.id == .monitor }
        #expect(plain?.rows.map(\.title) == ["CPU", "Memory", "Battery"])
        #expect(plain?.rows.map(\.value) == ["12%", "40%", "80%"])
        #expect(desk.monitor.history.isEmpty)
        desk = MenuBarPatterns.reduce(desk, .monitorExtras(true)).0
        desk = MenuBarPatterns.reduce(desk, .monitorSample(sample, at: Date(timeIntervalSince1970: 2))).0
        let extra = MenuBarPatterns.readouts(desk).first { $0.id == .monitor }
        #expect(extra?.rows.map(\.id) == ["cpu", "memory", "battery", "gpu", "temp", "fan", "network"])
        #expect(desk.monitor.history.count == 1)
        let supplied = MenuBarPatterns.Monitor.Sample(cpuPercent: 1, temperatureCelsius: .nan, fanRPM: -1,
                                                      downBytesPerSec: .infinity, upBytesPerSec: 1)
        let refused = MenuBarPatterns.reduce(desk, .monitorSample(supplied, at: Date(timeIntervalSince1970: 3))).0
        #expect(MenuBarPatterns.readouts(refused).first { $0.id == .monitor }?.rows.map(\.id) == ["cpu", "memory", "battery"])
    }

    @Test func monitorAlertNeedsThreeFreshSamplesAfterCooldown() {
        var desk = installed(.monitor)
        desk = MenuBarPatterns.reduce(desk, .monitorAlerts(true)).0
        let hot = MenuBarPatterns.Monitor.Sample(cpuPercent: 95, memoryPercent: 10, batteryPercent: 90)
        var effects: [MenuBarPatterns.Effect] = []
        for second in 0..<2 {
            let step = MenuBarPatterns.reduce(desk, .monitorSample(hot, at: Date(timeIntervalSince1970: Double(second))))
            desk = step.0
            effects.append(contentsOf: step.1)
        }
        #expect(effects.isEmpty)
        #expect(desk.monitor.sustain["cpu"] == 2)
        let third = MenuBarPatterns.reduce(desk, .monitorSample(hot, at: Date(timeIntervalSince1970: 2)))
        #expect(third.1 == [.raiseAlert("cpu")])
        #expect(third.0.monitor.sustain["cpu"] == 0)
        var during = third.0
        var blocked: [MenuBarPatterns.Effect] = []
        for second in 0..<3 {
            let step = MenuBarPatterns.reduce(during, .monitorSample(hot, at: Date(timeIntervalSince1970: 3 + Double(second))))
            during = step.0
            blocked.append(contentsOf: step.1)
        }
        #expect(blocked.isEmpty)
        #expect(during.monitor.sustain["cpu"] == 0)
        let one = MenuBarPatterns.reduce(during, .monitorSample(hot, at: Date(timeIntervalSince1970: 63)))
        #expect(one.1.isEmpty)
        #expect(one.0.monitor.sustain["cpu"] == 1)
        let two = MenuBarPatterns.reduce(one.0, .monitorSample(hot, at: Date(timeIntervalSince1970: 64)))
        #expect(two.1.isEmpty)
        let three = MenuBarPatterns.reduce(two.0, .monitorSample(hot, at: Date(timeIntervalSince1970: 65)))
        #expect(three.1 == [.raiseAlert("cpu")])
        let calm = MenuBarPatterns.Monitor.Sample(cpuPercent: 10)
        let reset = MenuBarPatterns.reduce(three.0, .monitorSample(calm, at: Date(timeIntervalSince1970: 200)))
        #expect(reset.1.isEmpty)
        #expect(reset.0.monitor.sustain["cpu"] == 0)
    }

    @Test func switcherPreviewsStayOffWithoutScreenConsent() {
        var desk = installed(.switcher)
        let mail = MenuBarPatterns.Switcher.App(id: "mail", name: "Mail", display: "Built-in",
                                                windows: [.init(id: "w1", title: "Inbox")])
        let notes = MenuBarPatterns.Switcher.App(id: "notes", name: "Notes", display: "Studio",
                                                 windows: [.init(id: "w2", title: "Draft")])
        desk = MenuBarPatterns.reduce(desk, .switcherApps([mail, notes])).0
        let refused = MenuBarPatterns.reduce(desk, .switcherPreviews(true))
        #expect(refused.1.isEmpty)
        #expect(!refused.0.switcher.previews)
        #expect(refused.0.switcher.note == MenuBarPatterns.Switcher.previewRefusal)
        #expect(MenuBarPatterns.capturesPixels == false)
        desk = MenuBarPatterns.reduce(refused.0, .switcherScreenConsent(true)).0
        #expect(!desk.switcher.previews)
        let allowed = MenuBarPatterns.reduce(desk, .switcherPreviews(true))
        #expect(allowed.0.switcher.previews)
        #expect(allowed.1.isEmpty)
        let filtered = MenuBarPatterns.reduce(allowed.0, .switcherQuery("inb")).0
        let rows = MenuBarPatterns.readouts(filtered).first { $0.id == .switcher }?.rows ?? []
        #expect(rows.map(\.id) == ["mail"])
        let chosen = MenuBarPatterns.reduce(filtered, .switcherChoose(appID: "mail", windowID: "w1"))
        #expect(chosen.1 == [.focusWindow(appID: "mail", windowID: "w1")])
        let missed = MenuBarPatterns.reduce(filtered, .switcherChoose(appID: "notes", windowID: "w2"))
        #expect(missed.1.isEmpty)
        let revoked = MenuBarPatterns.reduce(allowed.0, .switcherScreenConsent(false))
        #expect(!revoked.0.switcher.previews)
        #expect(revoked.1.isEmpty)
    }

    @Test func shelfKeepsALinkAndDropsTheOldestUnpinned() {
        var desk = installed(.shelf)
        let linkID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let parked = MenuBarPatterns.reduce(desk, .shelfPark("  https://example.com/a?utm_source=ad  ", id: linkID))
        #expect(parked.1.isEmpty)
        #expect(parked.0.shelf.items.count == 1)
        #expect(parked.0.shelf.items[0].kind == .link)
        #expect(parked.0.shelf.items[0].title == "example.com")
        #expect(parked.0.shelf.items[0].payload == "https://example.com/a?utm_source=ad")
        let blank = MenuBarPatterns.reduce(parked.0, .shelfPark("   ", id: UUID()))
        #expect(blank.0.shelf.items.count == 1)
        let hidden = MenuBarPatterns.reduce(MenuBarPatterns.Desk(), .shelfPark("/tmp/note.txt", id: UUID()))
        #expect(hidden.0.shelf.items.isEmpty)
        desk = parked.0
        var ids: [UUID] = []
        for index in 0..<MenuBarPatterns.Shelf.capacity {
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 2))!
            ids.append(id)
            desk = MenuBarPatterns.reduce(desk, .shelfPark("note \(index)", id: id)).0
        }
        #expect(desk.shelf.items.count == MenuBarPatterns.Shelf.capacity)
        #expect(desk.shelf.items.contains { $0.id == linkID } == false)
        #expect(desk.shelf.items.first?.id == ids[0])
        desk = MenuBarPatterns.reduce(desk, .shelfPin(ids[0])).0
        let extra = UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!
        desk = MenuBarPatterns.reduce(desk, .shelfPark("newer", id: extra)).0
        #expect(desk.shelf.items.count == MenuBarPatterns.Shelf.capacity)
        #expect(desk.shelf.items.contains { $0.id == ids[0] })
        #expect(desk.shelf.items.contains { $0.id == ids[1] } == false)
        #expect(desk.shelf.items.contains { $0.id == extra })
        let file = MenuBarPatterns.reduce(installed(.shelf), .shelfPark("/tmp/demo.txt", id: extra)).0
        #expect(file.shelf.items[0].kind == .file)
        #expect(file.shelf.items[0].title == "demo.txt")
    }

    @Test func aFullPinnedShelfRefusesAnotherItem() {
        var desk = installed(.shelf)
        var ids: [UUID] = []
        for index in 0..<MenuBarPatterns.Shelf.capacity {
            let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 20))!
            ids.append(id)
            desk = MenuBarPatterns.reduce(desk, .shelfPark("note \(index)", id: id)).0
            desk = MenuBarPatterns.reduce(desk, .shelfPin(id)).0
        }
        #expect(desk.shelf.items.count == MenuBarPatterns.Shelf.capacity)
        let extra = UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!
        let refused = MenuBarPatterns.reduce(desk, .shelfPark("another", id: extra))
        #expect(refused.0.shelf.items.count == MenuBarPatterns.Shelf.capacity)
        #expect(refused.0.shelf.items.contains { $0.id == extra } == false)
        #expect(refused.0.shelf.items.map(\.id) == ids)
    }

    @Test func islandRefusesTheCameraWithoutConsent() {
        var desk = installed(.island)
        let asked = MenuBarPatterns.reduce(desk, .islandAskCamera(true))
        #expect(asked.1.isEmpty)
        #expect(!asked.0.island.camera)
        #expect(asked.0.island.note == MenuBarPatterns.Island.cameraRefusal)
        let lyrics = MenuBarPatterns.reduce(asked.0, .islandLyrics(true))
        #expect(lyrics.0.island.lyrics)
        #expect(!lyrics.0.island.camera)
        desk = MenuBarPatterns.reduce(asked.0, .islandCameraConsent(true)).0
        #expect(desk.island.note.isEmpty)
        desk = MenuBarPatterns.reduce(desk, .islandAskCamera(true)).0
        #expect(desk.island.camera)
        desk = MenuBarPatterns.reduce(desk, .islandOrder([.downloads, .music, .music, .timers])).0
        #expect(desk.island.sections == [.downloads, .music, .timers])
        let rows = MenuBarPatterns.readouts(desk).first { $0.id == .island }?.rows.map(\.title)
        #expect(rows == ["Downloads", "Music", "Timers"])
        let revoked = MenuBarPatterns.reduce(desk, .islandCameraConsent(false))
        #expect(!revoked.0.island.camera)
        #expect(MenuBarPatterns.statusItemCount == 0)
    }

    @Test func captureArmsColorWithoutScreenRecordingAndRefusesText() {
        var desk = installed(.capture)
        let text = MenuBarPatterns.reduce(desk, .captureArm(.text))
        #expect(text.1.isEmpty)
        #expect(text.0.capture.armed == nil)
        #expect(text.0.capture.note == MenuBarPatterns.Capture.screenRefusal)
        let color = MenuBarPatterns.reduce(desk, .captureArm(.color))
        #expect(color.1 == [.armCapture(.color)])
        #expect(color.0.capture.armed == .color)
        #expect(color.0.capture.note.isEmpty)
        let kept = MenuBarPatterns.reduce(color.0, .captureArm(.qr))
        #expect(kept.1.isEmpty)
        #expect(kept.0.capture.armed == .color)
        #expect(kept.0.capture.note == MenuBarPatterns.Capture.screenRefusal)
        let cancelled = MenuBarPatterns.reduce(color.0, .captureCancel)
        #expect(cancelled.1.isEmpty)
        #expect(cancelled.0.capture.armed == nil)
        #expect(cancelled.0.capture.note == MenuBarPatterns.Capture.choose)
        desk = MenuBarPatterns.reduce(desk, .captureScreenConsent(true)).0
        let armed = MenuBarPatterns.reduce(desk, .captureArm(.record))
        #expect(armed.1 == [.armCapture(.record)])
        let lost = MenuBarPatterns.reduce(armed.0, .captureScreenConsent(false))
        #expect(lost.0.capture.armed == nil)
        #expect(lost.1.isEmpty)
        let colorStays = MenuBarPatterns.reduce(color.0, .captureScreenConsent(false))
        #expect(colorStays.0.capture.armed == .color)
        #expect(colorStays.1.isEmpty)
        let glass = MenuBarPatterns.reduce(color.0, .captureMagnifier(true))
        #expect(glass.0.capture.magnifier)
        #expect(glass.1.isEmpty)
        #expect(glass.0.capture.armed == .color)
    }
}
