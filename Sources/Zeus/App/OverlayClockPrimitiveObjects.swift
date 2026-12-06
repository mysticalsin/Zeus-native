import Foundation
import ZeusCore

/// Turns overlay-clock F21 marks into capture-space objects the existing canvas can stroke or label.
/// The presenter stamps the capture id. A path is the bounded hull. A label is the flat fallback.
enum OverlayClockPrimitiveObjects {
    static func make(_ drawn: [OverlayClockDrawnObject]) -> [ExplanationObject] {
        drawn.compactMap { item in
            switch item.kind {
            case .path:
                guard let first = item.points.first, item.points.count >= 3 else { return nil }
                var relative = item.points.map { ExplanationVector3(x: $0.x - first.x, y: $0.y - first.y, z: 0) }
                if relative.last != .zero { relative.append(.zero) }
                return ExplanationObject(
                    id: item.id, space: .capture,
                    geometry: .init(kind: .path, points: relative),
                    transform: .init(position: .init(x: first.x, y: first.y, z: 0)),
                    style: .init(fill: .secondary, stroke: .ink, lineWidth: 2, opacity: item.opacity, material: .matte),
                    accessibleDescription: item.accessibleDescription)
            case .label:
                let origin = item.points.first ?? .init(x: 0, y: 0)
                let text = item.text ?? item.id
                guard !text.isEmpty else { return nil }
                return ExplanationObject(
                    id: item.id, space: .capture,
                    geometry: .init(kind: .label),
                    transform: .init(position: .init(x: origin.x, y: origin.y, z: 0)),
                    text: text,
                    accessibleDescription: item.accessibleDescription)
            }
        }
    }
}
