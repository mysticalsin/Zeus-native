import SwiftUI
import ZeusCore

/// What the strip can do. The notch controller fills these in; a snapshot passes empty ones.
struct LiveStripActions {
    var stop: () -> Void = {}
    var resume: () -> Void = {}
    var retry: () -> Void = {}
    var submitText: (String) -> Void = { _ in }
    var requestKeyboard: () -> Void = {}
    var approve: () -> Void = {}
    var cancelConfirmation: () -> Void = {}
    var hoverChanged: (Bool) -> Void = { _ in }
}

enum LiveStripLayout {
    static let width: CGFloat = AlertSurfaceFit.capsuleWidth
    static let collapsedHeight: CGFloat = 40
    static let expandedHeight: CGFloat = 164

    /// Where the pointer has to be for the strip to take the mouse, in screen coordinates (origin bottom left).
    static func hitRect(screenMaxY: CGFloat, anchorMidX: CGFloat, closedBodyHeight: CGFloat, topOffset: CGFloat) -> CGRect {
        let top = screenMaxY - AlertSurfaceFit.topInset(closedBodyHeight: closedBodyHeight, topOffset: topOffset)
        return CGRect(x: anchorMidX - width / 2, y: top - expandedHeight - 8, width: width, height: expandedHeight + 8)
    }
}

/// The Zeus Live strip under the notch (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 5), left to right: state dot,
/// transcript, step chip, privacy badge, Stop. Hovering expands it to the last three exchanges and a text field.
struct LiveStripView: View {
    let model: LiveStripModel
    var actions = LiveStripActions()
    /// Snapshots and tests force the expanded layout.
    var forceExpanded = false
    @State private var isHovering = false
    @State private var typed = ""

    private var expanded: Bool { forceExpanded || isHovering }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if expanded { expandedBody }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: LiveStripLayout.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.black.opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LiveRimStyle.outerLight.opacity(0.5), lineWidth: 1))
        .onHover { inside in
            isHovering = inside
            actions.hoverChanged(inside)
        }
        .animation(Motion.reducible(.easeOut(duration: 0.18)), value: expanded)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Zeus Live, \(model.statusWord), \(model.privacyLabel)")
    }

    private var header: some View {
        HStack(spacing: 8) {
            LiveStateDot(phase: model.phase)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.statusWord)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary)
                if let line = transcriptLine {
                    Text(line)
                        .font(.system(size: 11, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.cloudPrimary.opacity(0.7))
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            Spacer(minLength: 4)
            if let chip = model.stepChip, model.phase == .acting {
                Text(chip.text)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                    .overlay(Capsule().strokeBorder(LiveRimStyle.outerLight.opacity(0.4), lineWidth: 1))
            }
            LivePrivacyBadgeView(state: model.privacy, label: model.privacyLabel)
            if model.phase == .asking {
                LiveButton(help: "Allow once", isProminent: true, action: actions.approve) {
                    Text("Allow").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.cloudPrimary)
                }
                LiveButton(help: "Not now", action: actions.cancelConfirmation) {
                    Text("Not now").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.cloudPrimary)
                }
            }
            if model.phase == .paused {
                LiveButton(help: "Resume", isProminent: true, action: actions.resume) {
                    Text("Resume").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.cloudPrimary)
                }
            }
            if model.phase == .error {
                LiveButton(help: "Retry", isProminent: true, action: actions.retry) {
                    Text("Retry").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Theme.cloudPrimary)
                }
            }
            if model.phase != nil {
                LiveButton(help: "Stop listening", action: actions.stop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.cloudPrimary)
                }
            }
        }
    }

    private var transcriptLine: String? {
        if let seconds = model.approvalSecondsLeft, model.phase == .asking { return "Waiting for you, \(seconds) s" }
        if !model.replyLine.isEmpty, model.phase != .listening { return model.replyLine }
        return model.partialTranscript.isEmpty ? nil : model.partialTranscript
    }

    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(model.exchanges.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary.opacity(0.85))
                    .lineLimit(2)
            }
            if model.exchanges.isEmpty {
                Text("Say what you want done, or type it here.")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.cloudPrimary.opacity(0.55))
            }
            TextField("Type to Zeus", text: $typed)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.cloudPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(LiveRimStyle.outerLight.opacity(0.35), lineWidth: 1))
                .onTapGesture { actions.requestKeyboard() }
                .onSubmit {
                    let line = typed
                    typed = ""
                    actions.submitText(line)
                }
        }
    }
}

/// The state dot: green listening, blue working, amber asking, grey paused, green done, red error.
struct LiveStateDot: View {
    let phase: LivePhase?

    private var color: Color {
        switch phase {
        case .listening, .done: Color(red: 0.30, green: 0.85, blue: 0.45)
        case .preparing, .acting: Theme.sky
        case .asking: Color(red: 1.0, green: 0.72, blue: 0.2)
        case .paused: Color.gray
        case .error: Color(red: 1.0, green: 0.35, blue: 0.35)
        case nil: Color.gray.opacity(0.6)
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay(Circle().strokeBorder(LiveRimStyle.outerLight, lineWidth: 1).padding(-1))
            .accessibilityHidden(true)
    }
}

/// On this Mac (green outline, house), Live (filled accent, channel glyphs) or Paused (grey).
struct LivePrivacyBadgeView: View {
    let state: LivePrivacyState
    let label: String

    private var glyphs: [String] {
        switch state {
        case .onThisMac: ["house.fill"]
        case .live(let channels): LivePrivacyBadge.glyphs(for: channels)
        case .paused: ["pause.fill"]
        }
    }

    private var tint: Color {
        switch state {
        case .onThisMac: Color(red: 0.30, green: 0.85, blue: 0.45)
        case .live: Theme.bolt
        case .paused: Color.gray
        }
    }

    private var isFilled: Bool {
        if case .live = state { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(glyphs, id: \.self) { name in
                Image(systemName: name).font(.system(size: 9, weight: .bold))
            }
            Text(label).font(.system(size: 10, weight: .semibold, design: .rounded)).lineLimit(1)
        }
        .foregroundStyle(isFilled ? Theme.storm : tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(isFilled ? tint : Color.clear))
        .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
        .accessibilityLabel("Privacy: \(label)")
    }
}
