import SwiftUI
import ZeusCore

/// Holds the one sound-desk state and carries its effects to the Mac port.
@MainActor
final class SoundDeskModel: ObservableObject {
    static let shared = SoundDeskModel()

    @Published private(set) var state: SoundDesk.State
    @Published private(set) var note: String?
    private let port = SoundDeskMacPort()
    private var timer: Timer?

    init() {
        var hiding = Set<String>()
        if let bundle = Bundle.main.bundleIdentifier, !bundle.isEmpty {
            hiding.insert(bundle)
        }
        hiding.insert("pid:\(ProcessInfo.processInfo.processIdentifier)")
        state = .closed(hiding: hiding)
    }

    var notch: SoundDeskNotch { SoundDeskNotch.make(state) }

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
    }

    private func refresh() {
        let shot = port.snapshot(hiding: state.hiding)
        step(.apps(shot.apps))
        step(.routes(shot.routes))
        step(.mic(shot.mic))
    }

    private func arm() {
        guard timer == nil else { return }
        timer = PointingTimers.repeating(every: MenuBarMeters.refreshInterval) { [weak self] in
            self?.refresh()
        }
    }

    private func step(_ event: SoundDesk.Event) {
        let (next, report) = SoundDeskSession.step(state, event, port: port)
        state = next
        if let note = SoundDeskWriter.deviceNote(for: report) {
            self.note = note
        } else if !report.accepted.isEmpty || !report.refused.isEmpty {
            note = nil
        }
    }
}

/// The Sound control beside the output list. It does not add a menu-bar icon.
struct SoundDeskToggle: View {
    @ObservedObject var model: SoundDeskModel

    var body: some View {
        let open = model.notch.visible
        GlyphButton(symbol: "slider.horizontal.3", size: 12, tint: Theme.cloudSecondary,
                    label: open ? "Hide sound" : "Sound", active: open) {
            model.toggleSection()
        }
        .accessibilityLabel(open ? "Hide sound" : "Sound")
    }
}

/// Rows bound to `SoundDeskNotch`, which takes its words from `SoundDeskReadout`.
struct SoundDeskRows: View {
    @ObservedObject var model: SoundDeskModel

    var body: some View {
        let notch = model.notch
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
                laneRow(lane, routes: notch.routes)
            }
            if let more = notch.more {
                Text(more.value)
                    .font(TopBarStyle.label(10).monospacedDigit())
                    .foregroundStyle(Theme.cloudQuiet)
                    .accessibilityLabel(more.accessibilityLabel)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private func microphoneRow(_ row: SoundDeskReadout.Row) -> some View {
        HStack(spacing: 8) {
            Text(row.title)
                .font(TopBarStyle.label(11, .semibold))
                .foregroundStyle(Theme.cloudPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(row.value)
                .font(TopBarStyle.label(11).monospacedDigit())
                .foregroundStyle(Theme.cloudSecondary)
            Button(model.state.micWord == .muted ? "Unmute microphone" : "Mute microphone") {
                model.perform(model.state.micWord == .muted ? .requestMicLive : .requestMicMute)
            }
            .buttonStyle(PressableStyle())
            .font(TopBarStyle.label(10, .semibold))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.accessibilityLabel)
    }

    private func laneRow(_ lane: SoundDeskNotch.Lane, routes: [SoundDesk.RouteFact]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(lane.title)
                    .font(TopBarStyle.label(11, .semibold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(lane.value)
                    .font(TopBarStyle.label(11).monospacedDigit())
                    .foregroundStyle(Theme.cloudSecondary)
                Button(lane.muted ? "Unmute" : "Mute") {
                    model.perform(.toggleMute(id: lane.id))
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                Button(lane.pinned ? "Unpin" : "Pin") {
                    model.perform(lane.pinned ? .unpin(id: lane.id) : .pin(id: lane.id))
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                Menu {
                    Button("Default") { model.perform(.chooseOutput(id: lane.id, uid: nil)) }
                    ForEach(routes) { route in
                        Button(route.name) { model.perform(.chooseOutput(id: lane.id, uid: route.uid)) }
                    }
                } label: {
                    Text(lane.outputName)
                        .font(TopBarStyle.label(10))
                        .lineLimit(1)
                }
                .accessibilityLabel("Output for \(lane.title), \(lane.outputName)")
            }
            Slider(value: Binding(
                get: { lane.volume },
                set: { model.perform(.setVolume(id: lane.id, unit: $0)) }
            ), in: 0...SoundDesk.boostCeiling)
            .accessibilityLabel(lane.accessibilityLabel)
        }
    }
}
