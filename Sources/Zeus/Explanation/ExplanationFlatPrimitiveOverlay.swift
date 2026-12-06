import SwiftUI
import ZeusCore

/// Flat drawing of bounded F21 solids. It is the park when SceneKit cannot draw.
/// The rects come from `OverlayClockDraw`; this view only scales them into the offered size.
struct ExplanationFlatPrimitiveOverlay: View {
    let frame: OverlayClockFrame
    let viewport: ExplanationSize2

    var body: some View {
        Canvas { context, size in
            let scaleX = viewport.width > 0 ? size.width / viewport.width : 1
            let scaleY = viewport.height > 0 ? size.height / viewport.height : 1
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            var fallbackRow = 0
            for primitive in frame.primitives where frame.parked || primitive.flatFallback {
                if let bounds = primitive.bounds {
                    let rect = CGRect(x: bounds.x * scaleX, y: bounds.y * scaleY,
                                      width: max(1, bounds.width * scaleX), height: max(1, bounds.height * scaleY))
                    let shade = primitive.shade ?? 0.45
                    context.fill(path(primitive.shape, in: rect), with: .color(Theme.accent.opacity(shade)))
                    context.stroke(path(primitive.shape, in: rect), with: .color(Theme.accentDeep.opacity(0.9)), lineWidth: 1.5)
                } else {
                    let box = CGRect(x: 8, y: 8 + CGFloat(fallbackRow) * 18, width: max(0, size.width - 16), height: 16)
                    fallbackRow += 1
                    let title = primitive.accessibleDescription.isEmpty ? primitive.shape : primitive.accessibleDescription
                    context.draw(Text(title).font(.system(size: 11)), in: box)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: String {
        let names = frame.primitives.map(\.accessibleDescription).filter { !$0.isEmpty }
        if names.isEmpty { return "Flat overlay. 3D rendering is unavailable." }
        return "Flat overlay. " + names.joined(separator: ". ")
    }

    private func path(_ shape: String, in rect: CGRect) -> Path {
        if shape == "sphere" { return Path(ellipseIn: rect) }
        if shape == "cone" {
            var triangle = Path()
            triangle.move(to: CGPoint(x: rect.midX, y: rect.minY))
            triangle.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            triangle.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            triangle.closeSubpath()
            return triangle
        }
        let radius = min(6, min(rect.width, rect.height) / 4)
        return Path(roundedRect: rect, cornerRadius: radius)
    }
}
