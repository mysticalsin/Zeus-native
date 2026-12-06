import SwiftUI
import ZeusCore

/// Tool ink on a clear overlay. The overlay host owns the panel, the level, and click-through.
/// This view does not fill the desktop and does not take the pointer unless the host asks.
struct WhiteboardToolCanvas: View {
    @Binding var session: WhiteboardToolSession
    var acceptsPointer: Bool = WhiteboardOverlaySurface.capturesPointerByDefault
    @State private var dragging = false

    var body: some View {
        let marks = session.marks
        let draft = session.draft
        let marquee = session.marquee
        let selection = session.selection
        let reduceMotion = session.reduceMotion || Motion.reduced
        let drawn = Canvas { context, size in
            let commands = WhiteboardToolRender.commands(
                marks: marks,
                draft: draft,
                marquee: marquee,
                selection: selection,
                reduceMotion: reduceMotion
            )
            InkToolPainter.draw(commands, size: size, in: &context)
        }
        .background(Color.clear)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Whiteboard")
        .accessibilityValue(session.accessibilitySummary)
        .allowsHitTesting(acceptsPointer)
        .contentShape(Rectangle())
        if acceptsPointer {
            drawn.gesture(drag)
        } else {
            drawn
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let point = inkPoint(value.location)
                update { session in
                    if dragging {
                        session.move(point)
                    } else {
                        session.begin(point)
                        dragging = true
                    }
                }
            }
            .onEnded { value in
                update { session in
                    session.end(inkPoint(value.location))
                }
                dragging = false
            }
    }

    private func inkPoint(_ location: CGPoint) -> InkToolPoint {
        InkToolPoint(x: Double(location.x), y: Double(location.y))
    }

    private func update(_ body: (inout WhiteboardToolSession) -> Void) {
        var copy = session
        body(&copy)
        session = copy
    }
}

/// Weight, colour, and dash, plus the tool list. A bounded control, not the drawing surface.
struct WhiteboardToolPalette: View {
    @Binding var session: WhiteboardToolSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(WhiteboardTool.allCases) { tool in
                    Button {
                        update { $0.selectTool(tool) }
                    } label: {
                        Image(systemName: tool.symbol)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.bordered)
                    .tint(session.tool == tool ? Color.accentColor : Color.secondary)
                    .help("\(tool.title) (\(tool.shortcut))")
                    .accessibilityLabel(tool.title)
                    .accessibilityHint(tool.shortcut)
                    .accessibilityAddTraits(session.tool == tool ? AccessibilityTraits.isSelected : AccessibilityTraits())
                }
            }
            HStack(spacing: 6) {
                ForEach(InkToolColor.palette, id: \.hex) { color in
                    Button {
                        update { $0.style.color = color }
                    } label: {
                        Circle()
                            .fill(InkToolPainter.color(color))
                            .frame(width: 16, height: 16)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(session.style.color == color ? 0.9 : 0.2), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.hex)
                }
                ForEach(InkToolDash.allCases, id: \.self) { dash in
                    Button(dash.title) {
                        update { $0.style.dash = dash }
                    }
                    .buttonStyle(.bordered)
                    .tint(session.style.dash == dash ? Color.accentColor : Color.secondary)
                }
                Button("Weight \(InkToolPainter.weightLabel(session.style.weight))") {
                    update { session in
                        let steps = [1.5, 2.5, 5.0, 9.0]
                        let next = steps.first { $0 > session.style.weight + 0.1 } ?? steps[0]
                        session.style.weight = next
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func update(_ body: (inout WhiteboardToolSession) -> Void) {
        var copy = session
        body(&copy)
        session = copy
    }
}

enum InkToolPainter {
    static func draw(_ commands: [WhiteboardDrawCommand], size: CGSize, in context: inout GraphicsContext) {
        for command in commands {
            switch command {
            case .clearBackdrop:
                // The host's clear window is the desktop. Do not paint a page.
                break
            case .stroke(let points, let style, let closed):
                if points.count == 1, let only = points.first {
                    let radius = CGFloat(style.weight) / 2
                    let dot = CGRect(
                        x: CGFloat(only.x) - radius,
                        y: CGFloat(only.y) - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                    context.fill(Path(ellipseIn: dot), with: .color(color(style.color)))
                    continue
                }
                guard let path = path(points, closed: closed) else { continue }
                context.stroke(
                    path,
                    with: .color(color(style.color)),
                    style: StrokeStyle(
                        lineWidth: CGFloat(style.weight),
                        lineCap: .round,
                        lineJoin: .round,
                        dash: style.dash.intervals(weight: style.weight).map { CGFloat($0) }
                    )
                )
            case .fill(let points, let fill, let alpha):
                if WhiteboardToolRender.isOpaquePaper(command, width: Double(size.width), height: Double(size.height)) { continue }
                guard points.count >= 3, let path = path(points, closed: true) else { continue }
                context.fill(path, with: .color(color(fill).opacity(alpha)))
            case .text(let string, let origin, let fill, let fontSize):
                context.draw(
                    Text(string).font(.system(size: CGFloat(fontSize), weight: .medium)).foregroundStyle(color(fill)),
                    at: CGPoint(x: origin.x, y: origin.y),
                    anchor: .topLeading
                )
            }
        }
    }

    static func color(_ ink: InkToolColor) -> Color {
        Color(.sRGB, red: ink.red, green: ink.green, blue: ink.blue, opacity: 1)
    }

    static func weightLabel(_ weight: Double) -> String {
        String(format: "%.1f", weight)
    }

    private static func path(_ points: [InkToolPoint], closed: Bool) -> Path? {
        guard let first = points.first else { return nil }
        var path = Path()
        path.move(to: CGPoint(x: first.x, y: first.y))
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: point.x, y: point.y))
        }
        if closed { path.closeSubpath() }
        return path
    }
}
