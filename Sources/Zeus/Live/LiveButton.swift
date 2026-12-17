import AppKit
import SwiftUI

/// The one button every Zeus Live surface uses, so the rules live in one place: a pointing-hand cursor on hover,
/// a hover state (fill +8%, rim to full opacity) and a 120 ms press. Nothing under `Z/Live` builds a raw `Button`
/// anywhere else; the lint test holds that.
struct LiveButton<Label: View>: View {
    let help: String
    var isProminent = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovering = false
    /// Whether this button's pointing-hand push is outstanding, so it is popped exactly once.
    @State private var pushedCursor = false

    private func setCursor(pushed: Bool) {
        guard pushed != pushedCursor else { return }
        pushedCursor = pushed
        if pushed { NSCursor.pointingHand.push() } else { NSCursor.pop() }
    }

    var body: some View {
        Button(action: action) { label() }
            .buttonStyle(LiveButtonStyle(isHovering: isHovering, isProminent: isProminent))
            .onHover { inside in
                isHovering = inside
                setCursor(pushed: inside)
            }
            // A button that disappears while hovered (a click removed it) never gets its "pointer left" call.
            .onDisappear { setCursor(pushed: false) }
            .help(help)
            .accessibilityLabel(help)
    }
}

struct LiveButtonStyle: ButtonStyle {
    let isHovering: Bool
    let isProminent: Bool

    func makeBody(configuration: Configuration) -> some View {
        let base = isProminent ? Theme.bolt.opacity(0.22) : Color.white.opacity(0.08)
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(base.opacity(isHovering ? 1.08 : 1)))
            .overlay(Capsule().strokeBorder(LiveRimStyle.outerLight.opacity(isHovering ? 1 : 0.55), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.reducible(.easeOut(duration: 0.12)), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}
