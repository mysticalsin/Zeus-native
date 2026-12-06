import Foundation

/// One share refresh for the explain drawing, the desktop explanation card, and the
/// walkthrough buddy. Windows created after a refresh take the visibility that refresh stored.
@MainActor
enum ExplainWalkthroughShareHub {
    private final class Box {
        weak var overlay: ExplanationOverlay?
        weak var card: ExplanationDesktopCard?
    }

    private static var boxes: [Box] = []
    private(set) static var visibleInShare = false

    static func track(_ overlay: ExplanationOverlay) {
        prune()
        guard !boxes.contains(where: { $0.overlay === overlay }) else { return }
        let box = Box()
        box.overlay = overlay
        boxes.append(box)
    }

    static func track(_ card: ExplanationDesktopCard) {
        prune()
        guard !boxes.contains(where: { $0.card === card }) else { return }
        let box = Box()
        box.card = card
        boxes.append(box)
    }

    static func untrack(overlay: ExplanationOverlay) {
        boxes.removeAll { $0.overlay === overlay || ($0.overlay == nil && $0.card == nil) }
    }

    static func untrack(card: ExplanationDesktopCard) {
        boxes.removeAll { $0.card === card || ($0.overlay == nil && $0.card == nil) }
    }

    static func apply(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        prune()
        for box in boxes {
            box.overlay?.applyScreenSharePolicy(visibleInShare: visibleInShare)
            box.card?.applyScreenSharePolicy(visibleInShare: visibleInShare)
        }
        WalkthroughController.shared.applyScreenSharePolicy(visibleInShare: visibleInShare)
    }

    private static func prune() {
        boxes.removeAll { $0.overlay == nil && $0.card == nil }
    }
}
