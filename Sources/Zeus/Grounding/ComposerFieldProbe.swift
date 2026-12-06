import AppKit
import SwiftUI
import ZeusCore

/// The chat composer's own bounds, in desktop points. This is the outer rounded control,
/// measured from the view that draws it. It is not a screenshot coordinate.
@MainActor
final class ComposerFieldAnchor {
    static let shared = ComposerFieldAnchor()
    private(set) var desktopRect: CGRect?
    private(set) var cornerRadiusPt = ComposerOutlineFixture.controlCornerRadiusPt
    private(set) var scrollOffset: CGPoint = .zero
    var onChange: (@MainActor () -> Void)?
    /// Reads the composer's current screen bounds. Window moves do not relayout the field.
    var republish: (@MainActor () -> Void)?

    func publish(desktopRect: CGRect, cornerRadiusPt: Double, scrollOffset: CGPoint) {
        guard GuidanceGeometry.rect(desktopRect), scrollOffset.x.isFinite, scrollOffset.y.isFinite else { return }
        guard self.desktopRect != desktopRect || self.cornerRadiusPt != cornerRadiusPt || self.scrollOffset != scrollOffset else { return }
        self.desktopRect = desktopRect
        self.cornerRadiusPt = cornerRadiusPt
        self.scrollOffset = scrollOffset
        onChange?()
    }
}

/// Reports the composer background's screen rectangle without taking clicks.
struct ComposerFieldProbe: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> ComposerProbeView {
        let view = ComposerProbeView()
        view.cornerRadius = cornerRadius
        return view
    }

    func updateNSView(_ view: ComposerProbeView, context: Context) {
        view.cornerRadius = cornerRadius
        view.publish()
    }
}

final class ComposerProbeView: NSView {
    var cornerRadius: CGFloat = CGFloat(ComposerOutlineFixture.controlCornerRadiusPt)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        publish()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        publish()
    }

    func publish() {
        guard let window, bounds.width > 1, bounds.height > 1 else { return }
        let onScreen = window.convertToScreen(convert(bounds, to: nil))
        let radius = Double(cornerRadius)
        let scroll = enclosingScrollView?.contentView.bounds.origin ?? .zero
        MainActor.assumeIsolated {
            ComposerFieldAnchor.shared.republish = { [weak self] in self?.publish() }
            ComposerFieldAnchor.shared.publish(desktopRect: onScreen, cornerRadiusPt: radius, scrollOffset: scroll)
        }
    }
}

/// In-process accessibility search for the Message Zeus field. Does not prompt for permission
/// and does not read the field's text.
@MainActor
enum ComposerAXGrounding {
    static func frame(in window: NSWindow) -> CGRect? {
        guard let content = window.contentView else { return nil }
        var seen = Set<ObjectIdentifier>()
        return search(content, seen: &seen, depth: 0)
    }

    private static func search(_ element: NSObject, seen: inout Set<ObjectIdentifier>, depth: Int) -> CGRect? {
        guard depth < 16, seen.insert(ObjectIdentifier(element)).inserted else { return nil }
        guard let ax = element as? any NSAccessibilityProtocol else { return nil }
        if ax.accessibilityIdentifier() == ComposerOutlineFixture.identifier {
            let frame = ax.accessibilityFrame()
            if GuidanceGeometry.rect(frame) { return frame }
        }
        for child in (ax.accessibilityChildren() ?? []) {
            guard let object = child as? NSObject else { continue }
            if let found = search(object, seen: &seen, depth: depth + 1) { return found }
        }
        return nil
    }
}
