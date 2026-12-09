import SwiftUI
import ZeusCore

/// Holds the one sound-desk state and carries its effects to the Mac port.
@MainActor
final class SoundDeskModel: ObservableObject {
    static let shared = SoundDeskModel()
    static let micStateDidChangeNotification = Notification.Name("app.zeus.soundDesk.micStateDidChange")
    private static let pinsKey = "soundDesk.pinnedApps.v1"

    @Published private(set) var state: SoundDesk.State
    @Published private(set) var note: String?
    @Published private(set) var inputDevices: [SoundDeskMacPort.InputDeviceFact] = []
    @Published var showAllLanes = false
    var onMicFeedback: (@MainActor @Sendable (String) -> Void)?
    private var port = SoundDeskMacPort()
    private weak var equaliser: EqualiserController?
    private var timer: Timer?

    init() {
        var hiding = Set<String>()
        if let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty {
            hiding.insert(bundle)
        }
        hiding.insert("pid:\(ProcessInfo.processInfo.processIdentifier)")
        state = .closed(hiding: hiding)
        restorePinnedApps()
    }

    func bindEqualiser(_ controller: EqualiserController) {
        equaliser = controller
        port = SoundDeskMacPort(
            applyAppGain: { [weak self, weak controller] id, unit in
                guard let controller else { return false }
                let name = self?.state.lanes.first(where: { $0.id == id })?.name ?? id
                return controller.applyDeskGain(bundleID: id, displayName: name, unit: unit)
            },
            applyAppRoute: { [weak self, weak controller] id, uid in
                guard let controller else { return false }
                let name = self?.state.lanes.first(where: { $0.id == id })?.name ?? id
                return controller.applyDeskRoute(bundleID: id, displayName: name, outputUID: uid)
            }
        )
        syncSavedLevelsFromEqualiser()
    }

    var notch: SoundDeskNotch { SoundDeskNotch.make(state, showAll: showAllLanes) }

    func toggleSection() {
        if state.open {
            rest()
            step(.closed)
        } else {
            refresh()
            step(.opened)
            arm()
        }
    }

    /// Toggles default input microphone mute from closed-notch shortcuts or menus.
    func toggleMicrophoneMute() {
        step(.mic(port.readMicrophone()))
        let action: SoundDeskRowAction = state.micWord == .muted ? .requestMicLive : .requestMicMute
        perform(action)
        step(.mic(port.readMicrophone()))
        NotificationCenter.default.post(name: Self.micStateDidChangeNotification, object: nil)
        switch state.micWord {
        case .muted:
            onMicFeedback?("Microphone muted")
        case .live:
            onMicFeedback?("Microphone live")
        case .unconfirmed:
            onMicFeedback?(SoundDeskReadout.unconfirmedWarning)
        case .noSwitch:
            onMicFeedback?("This input does not support hardware mute.")
        case .unavailable, .waiting:
            onMicFeedback?("Microphone mute state could not be read.")
        }
    }

    func selectInputDevice(uid: String) {
        guard port.setDefaultInput(uid: uid) else { return }
        if !TopBarStyle.isSnapshot {
            SettingsStore.shared.set(AudioPriorityPolicy.preferredInputSettingID, uid)
        }
        inputDevices = port.inputDevices()
        step(.mic(port.readMicrophone()))
        NotificationCenter.default.post(name: Self.micStateDidChangeNotification, object: nil)
    }

    func setInputGain(_ unit: Double) {
        guard port.setInputGain(unit) else { return }
        step(.mic(port.readMicrophone()))
    }

    /// Refresh while the Music page is showing and the section is open.
    func resume() {
        guard state.open else { return }
        refresh()
        arm()
    }

    func rest() {
        timer?.invalidate()
        timer = nil
    }

    func perform(_ action: SoundDeskRowAction) {
        step(ZeusCore.SoundDeskRows.event(for: action))
        switch action {
        case .pin, .unpin, .movePinned: persistPinnedApps()
        case .requestMicMute, .requestMicLive:
            NotificationCenter.default.post(name: Self.micStateDidChangeNotification, object: nil)
        default: break
        }
    }

    func movePinnedLane(id: String, delta: Int) {
        let pinnedIDs = state.lanes.filter(\.pinned).map(\.id)
        guard let idx = pinnedIDs.firstIndex(of: id) else { return }
        let target = idx + delta
        guard target >= 0, target < pinnedIDs.count else { return }
        if delta < 0 {
            perform(.movePinned(id: id, before: pinnedIDs[target]))
        } else {
            let nextAfter = target + 1 < pinnedIDs.count ? pinnedIDs[target + 1] : nil
            perform(.movePinned(id: id, before: nextAfter))
        }
    }

    private func refresh() {
        let shot = port.snapshot(hiding: state.hiding)
        inputDevices = port.inputDevices()
        step(.apps(shot.apps))
        syncSavedLevelsFromEqualiser()
        step(.routes(shot.routes))
        step(.mic(shot.mic))
    }

    private func syncSavedLevelsFromEqualiser() {
        guard let equaliser else { return }
        var updated = state
        var changed = false
        for index in updated.lanes.indices {
            let lane = updated.lanes[index]
            if lane.volume == SoundDesk.unity, !lane.muted,
               let saved = equaliser.savedDeskUnit(for: lane.id), saved != SoundDesk.unity {
                updated.lanes[index].volume = saved
                changed = true
            }
            if lane.outputUID == nil, let savedUID = equaliser.savedDeskRoute(for: lane.id) {
                updated.lanes[index].outputUID = savedUID
                changed = true
            }
        }
        if changed { state = updated }
    }

    private func restorePinnedApps() {
        guard !TopBarStyle.isSnapshot,
              let data = UserDefaults.standard.data(forKey: Self.pinsKey),
              let saved = try? JSONDecoder().decode([PinnedApp].self, from: data) else { return }
        let facts = saved.map { SoundDesk.AppFact(id: $0.id, name: $0.name, playing: false) }
        var next = SoundDesk.reduce(state, .apps(facts)).0
        for item in saved {
            next = SoundDesk.reduce(next, .pin(id: item.id)).0
        }
        state = next
    }

    private func persistPinnedApps() {
        guard !TopBarStyle.isSnapshot else { return }
        let pinned = state.lanes.filter(\.pinned).map { PinnedApp(id: $0.id, name: $0.name) }
        if let data = try? JSONEncoder().encode(pinned) {
            UserDefaults.standard.set(data, forKey: Self.pinsKey)
        }
    }

    private struct PinnedApp: Codable {
        var id: String
        var name: String
    }

    private func arm() {
        guard timer == nil else { return }
        timer = PointingTimers.repeating(every: MenuBarMeters.refreshInterval) { [weak self] in
            self?.refresh()
        }
    }

    private func step(_ event: SoundDesk.Event) {
        let priorWord = state.micWord
        let (next, report) = SoundDeskSession.step(state, event, port: port)
        state = next
        if next.micWord != priorWord {
            NotificationCenter.default.post(name: Self.micStateDidChangeNotification, object: nil)
        }
        if let note = SoundDeskWriter.deviceNote(for: report) {
            self.note = note
        } else if !report.accepted.isEmpty || !report.refused.isEmpty {
            note = nil
        }
    }
}

/// Mute's selected ink matches the grayed Music note. A live control keeps the primary tone.
private func musicMuteInk(_ muted: Bool) -> Color {
    muted ? Color.white.opacity(MusicIconTone.grayedOpacity) : Theme.cloudPrimary
}

/// The Sound control beside the output list. It does not add a menu-bar icon.
struct SoundDeskToggle: View {
    @ObservedObject var model: SoundDeskModel

    var body: some View {
        let open = model.notch.visible
        GlyphButton(symbol: "slider.horizontal.3", size: 12, tint: Theme.cloudSecondary,
                    label: open ? "Hide sound" : "Sound", active: open,
                    value: open ? "on" : "off", identifier: "music.soundDesk") {
            model.toggleSection()
        }
    }
}

/// Rows bound to `SoundDeskNotch`, which takes its words from `SoundDeskReadout`.
struct SoundDeskRows: View {
    @ObservedObject var model: SoundDeskModel

    var body: some View {
        let notch = model.notch
        let pinnedIDs = model.state.lanes.filter(\.pinned).map(\.id)
        VStack(alignment: .leading, spacing: 6) {
            Text(notch.title)
                .font(TopBarStyle.label(11, .bold))
                .foregroundStyle(Theme.cloudPrimary)
            if let warning = notch.warning {
                Text(warning)
                    .font(TopBarStyle.label(10, .semibold))
                    .foregroundStyle(Theme.ember)
                    .accessibilityLabel(warning)
            }
            if let note = model.note {
                Text(note)
                    .font(TopBarStyle.label(10))
                    .foregroundStyle(Theme.cloudSecondary)
                    .accessibilityLabel(note)
            }
            if let microphone = notch.microphone {
                microphoneRow(microphone)
            }
            if let empty = notch.empty {
                Text(empty.value)
                    .font(TopBarStyle.label(11))
                    .foregroundStyle(Theme.cloudQuiet)
                    .accessibilityLabel(empty.accessibilityLabel)
            }
            ForEach(notch.lanes) { lane in
                laneRow(lane, routes: notch.routes, pinnedIDs: pinnedIDs)
            }
            if let more = notch.more {
                Button("Show all (\(more.value))") {
                    model.showAllLanes = true
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold).monospacedDigit())
                .foregroundStyle(Theme.cloudSecondary)
                .accessibilityLabel("Show all apps, \(more.accessibilityLabel)")
            } else if model.showAllLanes && model.state.lanes.count > SoundDesk.readoutLimit {
                Button("Show fewer") {
                    model.showAllLanes = false
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(Theme.cloudQuiet)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private func microphoneRow(_ row: SoundDeskReadout.Row) -> some View {
        let activeInput = model.inputDevices.first(where: \.isDefault)?.name ?? "Default input"
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(row.title)
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                if model.inputDevices.count > 1 {
                    Menu {
                        ForEach(model.inputDevices) { device in
                            Button {
                                model.selectInputDevice(uid: device.uid)
                            } label: {
                                if device.isDefault {
                                    Label(device.name, systemImage: "checkmark")
                                } else {
                                    Text(device.name)
                                }
                            }
                        }
                    } label: {
                        Text(activeInput)
                            .font(TopBarStyle.label(10))
                            .foregroundStyle(Theme.cloudSecondary)
                            .lineLimit(1)
                    }
                    .accessibilityLabel("Input device, \(activeInput)")
                }
                Spacer(minLength: 8)
                Text(row.value)
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(model.state.micWord == .unconfirmed ? Theme.ember : Theme.cloudSecondary)
                let micMuted = model.state.micWord == .muted
                Button(micMuted ? "Unmute microphone" : "Mute microphone") {
                    model.perform(micMuted ? .requestMicLive : .requestMicMute)
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(musicMuteInk(micMuted))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                )
                .overlay(Capsule().strokeBorder(Color.white.opacity(micMuted ? 0.16 : 0), lineWidth: 1))
                .contentShape(Capsule())
                .accessibilityAddTraits(micMuted ? [.isSelected] : [])
                .accessibilityIdentifier("music.soundDesk.micMute")
            }
            if model.state.mic.gainAdjustable {
                let gain = model.state.mic.gain ?? 0.5
                HStack(spacing: 6) {
                    Text("Input level")
                        .font(TopBarStyle.label(9.5))
                        .foregroundStyle(Theme.cloudQuiet)
                    Slider(value: Binding(
                        get: { gain },
                        set: { model.setInputGain($0) }
                    ), in: 0...1)
                    .snapshotSafeSlider(value: gain, in: 0...1)
                    .accessibilityLabel("Microphone input level")
                    Text("\(Int((gain * 100).rounded()))%")
                        .font(TopBarStyle.label(9.5).monospacedDigit())
                        .foregroundStyle(Theme.cloudQuiet)
                        .frame(width: 30, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func laneRow(_ lane: SoundDeskNotch.Lane, routes: [SoundDesk.RouteFact], pinnedIDs: [String]) -> some View {
        let pinIndex = pinnedIDs.firstIndex(of: lane.id)
        let currentUID = model.state.lanes.first(where: { $0.id == lane.id })?.outputUID
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(lane.title)
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(lane.value)
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudSecondary)
                if let pinIndex, pinnedIDs.count > 1 {
                    if pinIndex > 0 {
                        Button {
                            model.movePinnedLane(id: lane.id, delta: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.cloudQuiet)
                        .accessibilityLabel("Move \(lane.title) up")
                    }
                    if pinIndex + 1 < pinnedIDs.count {
                        Button {
                            model.movePinnedLane(id: lane.id, delta: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.cloudQuiet)
                        .accessibilityLabel("Move \(lane.title) down")
                    }
                }
                Button(lane.muted ? "Unmute" : "Mute") {
                    model.perform(.toggleMute(id: lane.id))
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(musicMuteInk(lane.muted))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                )
                .overlay(Capsule().strokeBorder(Color.white.opacity(lane.muted ? 0.16 : 0), lineWidth: 1))
                .contentShape(Capsule())
                .accessibilityAddTraits(lane.muted ? [.isSelected] : [])
                Button(lane.pinned ? "Unpin" : "Pin") {
                    model.perform(lane.pinned ? .unpin(id: lane.id) : .pin(id: lane.id))
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(lane.pinned ? Theme.accent : Theme.cloudSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(lane.pinned ? Theme.accent.opacity(0.20) : Color.white.opacity(0.08))
                )
                .contentShape(Capsule())
                .accessibilityAddTraits(lane.pinned ? [.isSelected] : [])
                Menu {
                    Button {
                        model.perform(.chooseOutput(id: lane.id, uid: nil))
                    } label: {
                        if currentUID == nil {
                            Label("Default", systemImage: "checkmark")
                        } else {
                            Text("Default")
                        }
                    }
                    ForEach(routes) { route in
                        Button {
                            model.perform(.chooseOutput(id: lane.id, uid: route.uid))
                        } label: {
                            if currentUID == route.uid {
                                Label(route.name, systemImage: "checkmark")
                            } else {
                                Text(route.name)
                            }
                        }
                    }
                } label: {
                    Text(lane.outputName)
                        .font(TopBarStyle.label(10))
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                }
                .accessibilityLabel("Output for \(lane.title), \(lane.outputName)")
            }
            Slider(value: Binding(
                get: { lane.volume },
                set: { model.perform(.setVolume(id: lane.id, unit: $0)) }
            ), in: 0...SoundDesk.boostCeiling)
            .snapshotSafeSlider(value: lane.volume, in: 0...SoundDesk.boostCeiling)
            .accessibilityLabel(lane.accessibilityLabel)
        }
    }
}
