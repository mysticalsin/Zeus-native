import AppKit
import SwiftUI

/// An `NSHostingView` that accepts the first mouse click even when its hosting window is inactive
/// or non-activating, so close (`X`) and action buttons inside floating panels fire on the first click.
@MainActor
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A truly borderless keyable `NSPanel` with no `.titled` titlebar overlay to swallow top-edge clicks,
/// and with `hidesOnDeactivate = false` so utility/overlay panels stay visible until explicitly dismissed.
@MainActor
final class BorderlessKeyPanel: NSPanel {
    var onCancel: (() -> Void)?

    init(
        contentRect: NSRect,
        nonActivating: Bool = false,
        level: NSWindow.Level = .floating
    ) {
        let mask: NSWindow.StyleMask = nonActivating ? [.borderless, .nonactivatingPanel] : [.borderless]
        super.init(contentRect: contentRect, styleMask: mask, backing: .buffered, defer: false)
        animationBehavior = .none
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        self.level = level
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        ZeusWindowSharing.applyCurrent(to: self)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
