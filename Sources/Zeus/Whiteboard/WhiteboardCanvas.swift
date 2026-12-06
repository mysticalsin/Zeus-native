import SwiftUI
import ZeusCore

/// Marks on clear glass. The canvas itself has no fill, so the desktop stays visible.
struct WhiteboardCanvas: View {
    var model: WhiteboardOverlay
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motion = reduceMotion || Motion.reduced
        let marks = model.session.marks
        let draft = model.session.draft
        let selectedID = model.selectedNote?.id
        ZStack(alignment: .topLeading) {
            Color.clear
            Canvas { context, _ in
                for mark in marks {
                    paintMark(mark, selectedID: selectedID, reduceMotion: motion, in: &context)
                }
                if let draft {
                    paintMark(draft, selectedID: selectedID, reduceMotion: motion, in: &context)
                }
            }
            .allowsHitTesting(false)
            chip
            if let note = model.selectedNote {
                let field = model.noteBody(note.rect)
                TextField("Note", text: Binding(
                    get: { note.text },
                    set: { model.session.setStickyText($0, id: note.id) }
                ), axis: .vertical)
                .font(TopBarStyle.label(13))
                .foregroundStyle(Theme.cloudPrimary)
                .frame(width: field.width, height: field.height, alignment: .topLeading)
                .position(x: field.midX, y: field.midY)
                .accessibilityLabel("Sticky note")
            }
        }
        .onAppear { model.session.reduceMotion = motion }
        .onChange(of: reduceMotion) { _, value in
            model.session.reduceMotion = value || Motion.reduced
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Whiteboard")
        .accessibilityValue(model.summary)
    }

    private var chip: some View {
        HStack(spacing: 4) {
            ForEach(WhiteboardTool.allCases, id: \.self) { tool in
                Button(tool.title) { model.choose(tool) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11, weight: model.session.tool == tool ? .bold : .regular))
                    .foregroundStyle(model.session.tool == tool ? Theme.cloudPrimary : Theme.cloudSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(model.session.tool == tool ? Theme.accent.opacity(0.85) : Color.clear)
                    )
                    .accessibilityLabel(tool.title)
                    .accessibilityAddTraits(model.session.tool == tool ? .isSelected : [])
            }
            Button(model.patternTitle) { model.cyclePattern() }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.cloudSecondary)
                .accessibilityLabel("Stroke style, \(model.patternTitle)")
            Button("Ink") { model.cycleInk() }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(.sRGB, red: model.session.ink.red, green: model.session.ink.green, blue: model.session.ink.blue, opacity: 1))
                .accessibilityLabel("Ink colour")
            if model.session.selectedID != nil {
                Button("Delete") { model.session.deleteSelected() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.ember)
                    .accessibilityLabel("Delete selected mark")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: WhiteboardChrome.chip.width, height: WhiteboardChrome.chip.height, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.storm.opacity(0.82))
        )
        .position(x: WhiteboardChrome.chip.midX, y: WhiteboardChrome.chip.midY)
    }

}

/// Painting stays off the view so the canvas renderer does not touch the main-actor model.
private func paintMark(_ mark: WhiteboardMark, selectedID: UUID?, reduceMotion: Bool, in context: inout GraphicsContext) {
    let color = Color(.sRGB, red: mark.ink.red, green: mark.ink.green, blue: mark.ink.blue, opacity: 1)
    switch mark.body {
    case .sticky(let rect, let text):
        let card = CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        let wash = Double(WhiteboardBackdrop.stickyWash) / 255
        context.fill(Path(roundedRect: card, cornerRadius: 8), with: .color(color.opacity(wash)))
        paintStroke(stickyEdges(rect), ink: mark.ink, color: color, in: &context)
        if selectedID != mark.id, !text.isEmpty {
            context.draw(
                Text(text).font(TopBarStyle.label(13)).foregroundStyle(Theme.cloudPrimary),
                in: CGRect(x: rect.x + 8, y: rect.y + 26, width: max(rect.width - 16, 8), height: max(rect.height - 34, 8))
            )
        }
    case .arrow(let from, let to):
        let parts = WhiteboardGeometry.arrow(from: from, to: to, weight: mark.ink.weight)
        let shaft = WhiteboardGeometry.bowed(from: parts.shaftStart, to: parts.shaftEnd, reduceMotion: reduceMotion)
        paintStroke(pointPairs(shaft), ink: mark.ink, color: color, in: &context)
        var head = Path()
        head.move(to: CGPoint(x: parts.tip.x, y: parts.tip.y))
        head.addLine(to: CGPoint(x: parts.left.x, y: parts.left.y))
        head.addLine(to: CGPoint(x: parts.right.x, y: parts.right.y))
        head.closeSubpath()
        context.fill(head, with: .color(color))
    case .shape, .ink:
        paintStroke(WhiteboardGeometry.shapeSegments(mark.body, reduceMotion: reduceMotion), ink: mark.ink, color: color, in: &context)
    }
}

private func paintStroke(_ segments: [(BoardPoint, BoardPoint)], ink: WhiteboardInk, color: Color, in context: inout GraphicsContext) {
    var path = Path()
    for (start, end) in segments {
        path.move(to: CGPoint(x: start.x, y: start.y))
        path.addLine(to: CGPoint(x: end.x, y: end.y))
    }
    var style = StrokeStyle(lineWidth: CGFloat(ink.weight), lineCap: .round, lineJoin: .round)
    if let dash = ink.dash {
        style.dash = [CGFloat(dash.on), CGFloat(dash.off)]
    }
    context.stroke(path, with: .color(color), style: style)
}

private func pointPairs(_ points: [BoardPoint]) -> [(BoardPoint, BoardPoint)] {
    guard points.count >= 2 else { return [] }
    return (1..<points.count).map { (points[$0 - 1], points[$0]) }
}

private func stickyEdges(_ rect: BoardRect) -> [(BoardPoint, BoardPoint)] {
    let a = BoardPoint(x: rect.x, y: rect.y)
    let b = BoardPoint(x: rect.x + rect.width, y: rect.y)
    let c = BoardPoint(x: rect.x + rect.width, y: rect.y + rect.height)
    let d = BoardPoint(x: rect.x, y: rect.y + rect.height)
    return [(a, b), (b, c), (c, d), (d, a)]
}
