import SwiftUI
import ZeusCore

/// The 2D drawing used when SceneKit and RealityKit are not the host, and for any part that
/// cannot be projected. It reads one overlay-clock sample. It does not animate on its own.
struct ExplanationFlatWorldView: View {
    let frame: OverlayWorldFrame

    var body: some View {
        Canvas { context, size in
            let viewport = frame.viewport
            guard viewport.width > 0, viewport.height > 0, size.width > 0, size.height > 0 else { return }
            let scale = min(size.width / viewport.width, size.height / viewport.height)
            let origin = CGPoint(x: (size.width - viewport.width * scale) / 2,
                                 y: (size.height - viewport.height * scale) / 2)
            var unread = 0
            for mark in frame.marks.marks where mark.kind == .primitive || mark.kind == .callout {
                if let point = mark.points.first {
                    let center = CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
                    let radius = max(3, 4 + 3 * (mark.shade ?? 0.4))
                    let dot = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: dot), with: .color(.primary.opacity(0.85)))
                    if mark.kind == .callout, let text = mark.text, !text.isEmpty {
                        context.draw(Text(text).font(.system(size: 11)), at: CGPoint(x: center.x + radius + 4, y: center.y), anchor: .leading)
                    }
                } else if mark.flatFallback, unread < 4 {
                    let title = mark.accessibleDescription.isEmpty ? (mark.text ?? "") : mark.accessibleDescription
                    guard !title.isEmpty else { continue }
                    context.draw(Text(title).font(.system(size: 11)),
                                 at: CGPoint(x: 8, y: size.height - 14 - CGFloat(unread) * 16), anchor: .leading)
                    unread += 1
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(frame))
    }

    static func spoken(_ frame: OverlayWorldFrame) -> String {
        var seen: [String] = []
        for mark in frame.marks.marks where mark.kind == .primitive || mark.kind == .callout {
            let text = mark.accessibleDescription
            if !text.isEmpty, !seen.contains(text) { seen.append(text) }
        }
        var sentence = "Flat drawing"
        if !seen.isEmpty { sentence += ". " + seen.joined(separator: ". ") }
        if frame.marks.marks.contains(where: { $0.flatFallback && ($0.kind == .primitive || $0.kind == .callout) }) {
            sentence += ". Some parts stay labeled because they sit outside the view."
        }
        return sentence
    }
}
