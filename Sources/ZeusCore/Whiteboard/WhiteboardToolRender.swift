import Foundation

/// What a tool asks the overlay to paint. The first command is always a clear backdrop.
/// Nothing in this list fills the overlay with paper.
public enum WhiteboardDrawCommand: Equatable, Sendable {
    case clearBackdrop
    case stroke(points: [InkToolPoint], style: InkToolStyle, closed: Bool)
    case fill(points: [InkToolPoint], color: InkToolColor, alpha: Double)
    case text(string: String, origin: InkToolPoint, color: InkToolColor, size: Double)
}

public enum WhiteboardToolRender {
    public static let selectionColor = InkToolColor(red: 0.357, green: 0.486, blue: 0.980)

    public static func commands(
        marks: [WhiteboardMark],
        draft: WhiteboardMark?,
        marquee: InkToolBox?,
        selection: [String],
        reduceMotion: Bool
    ) -> [WhiteboardDrawCommand] {
        var commands: [WhiteboardDrawCommand] = [.clearBackdrop]
        for mark in marks {
            commands.append(contentsOf: markCommands(mark, reduceMotion: reduceMotion))
        }
        if let draft {
            commands.append(contentsOf: markCommands(draft, reduceMotion: reduceMotion))
        }
        if let marquee {
            commands.append(chrome(marquee))
        } else if !selection.isEmpty {
            let selected = marks.filter { selection.contains($0.id) }
            if let union = unionBounds(selected) {
                commands.append(chrome(union))
            }
        }
        return commands
    }

    /// A fill that would hide the desktop is not a tool. Callers drop it.
    public static func isOpaquePaper(_ command: WhiteboardDrawCommand, width: Double, height: Double) -> Bool {
        guard case .fill(let points, _, let alpha) = command, alpha >= 0.9, width > 0, height > 0 else { return false }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return false }
        let coversWidth = (maxX - minX) >= width * 0.9 && minX <= width * 0.05 && maxX >= width * 0.95
        let coversHeight = (maxY - minY) >= height * 0.9 && minY <= height * 0.05 && maxY >= height * 0.95
        return coversWidth && coversHeight
    }

    private static func markCommands(_ mark: WhiteboardMark, reduceMotion: Bool) -> [WhiteboardDrawCommand] {
        let sketch = InkToolSketch.path(for: mark, reduceMotion: reduceMotion)
        var commands: [WhiteboardDrawCommand] = []
        if sketch.fill.count >= 3, sketch.fillAlpha > 0 {
            commands.append(.fill(points: sketch.fill, color: mark.style.color, alpha: sketch.fillAlpha))
        }
        for stroke in sketch.strokes where stroke.count >= 1 {
            commands.append(.stroke(points: stroke, style: mark.style, closed: sketch.closed))
        }
        if !sketch.text.isEmpty, let origin = sketch.textOrigin {
            commands.append(.text(string: sketch.text, origin: origin, color: mark.style.color, size: InkToolSketch.textSize))
        }
        return commands
    }

    private static func chrome(_ box: InkToolBox) -> WhiteboardDrawCommand {
        let style = InkToolStyle(weight: 1.25, color: selectionColor, dash: .dashed)
        let corners = InkToolSketch.rectCorners(box.start, box.end)
        return .stroke(points: corners, style: style, closed: true)
    }

    private static func unionBounds(_ marks: [WhiteboardMark]) -> InkToolBox? {
        guard let first = marks.first else { return nil }
        var minX = first.bounds.minX
        var minY = first.bounds.minY
        var maxX = first.bounds.maxX
        var maxY = first.bounds.maxY
        for mark in marks.dropFirst() {
            minX = min(minX, mark.bounds.minX)
            minY = min(minY, mark.bounds.minY)
            maxX = max(maxX, mark.bounds.maxX)
            maxY = max(maxY, mark.bounds.maxY)
        }
        return InkToolBox(start: InkToolPoint(x: minX, y: minY), end: InkToolPoint(x: maxX, y: maxY))
    }
}
