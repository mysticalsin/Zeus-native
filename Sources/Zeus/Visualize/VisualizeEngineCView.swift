import SwiftUI
import ZeusCore

/// Native 120Hz Braun/Rams tactile 2D conceptual instrument canvas for Visualize Engine C.
///
/// Renders machined switchboard strips (`strip`), milled ordered lanes (`track`) with analytical
/// lift-arc promotion & chamfered eviction drop-off, single-active-thread Bezier pointers (`arcLink`),
/// hardware modules (`stageNode`), and bidirectional packet pipes (`flowPipe`).
struct VisualizeEngineCView: View {
    let frame: VisualizeEvaluatedFrame
    let theme: VisualizeTheme
    let sceneEpoch: Int
    let dt: Double
    let isPlaying: Bool

    @State private var animator = EngineCSpringAnimator()
    @State private var inspectedID: String?
    @State private var inspectedDetail: String?

    nonisolated static let virtualWidth: Double = 1000
    nonisolated static let virtualHeight: Double = 640

    var body: some View {
        GeometryReader { geo in
            let viewport = geo.size
            ZStack(alignment: .topLeading) {
                Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
                    let layout = StageLayout(viewport: size)

                    // 1. Braun/Rams architectural paper or dark obsidian backdrop + batched dot grid
                    drawBackdrop(ctx: &ctx, size: size)

                    // 2. Precompute resolved port rectangles for all non-connector elements
                    var rects: [String: CGRect] = [:]
                    for elem in frame.elementStates where elem.kind != .arcLink && elem.kind != .flowPipe {
                        rects[elem.id] = layout.rect(x: elem.x, y: elem.y, width: elem.width, height: elem.height)
                    }

                    // 3. Draw flow pipes behind nodes
                    for elem in frame.elementStates where elem.kind == .flowPipe {
                        drawFlowPipe(elem, rects: rects, layout: layout, ctx: &ctx)
                    }

                    // 4. Draw structural modules, strips, milled tracks, live plots, and matrices
                    for elem in frame.elementStates {
                        let rect = rects[elem.id] ?? .zero
                        let isSelected = (inspectedID == elem.id)
                        switch elem.kind {
                        case .stageNode:
                            drawStageNode(elem, rect: rect, selected: isSelected, ctx: &ctx)
                        case .strip:
                            drawStrip(elem, rect: rect, selected: isSelected, ctx: &ctx)
                        case .track:
                            drawTrack(elem, rect: rect, selected: isSelected, ctx: &ctx)
                        case .plot:
                            drawPlot(elem, rect: rect, selected: isSelected, ctx: &ctx)
                        case .matrix:
                            drawMatrix(elem, rect: rect, selected: isSelected, ctx: &ctx)
                        case .arcLink, .flowPipe:
                            break
                        }
                    }

                    // 5. Draw single-active-thread Bezier arcs on top so active pointers read crisply
                    for elem in frame.elementStates where elem.kind == .arcLink {
                        drawArcLink(elem, rects: rects, layout: layout, ctx: &ctx)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleTap(at: value.location, viewport: viewport)
                        }
                )

                if let detail = inspectedDetail, let id = inspectedID,
                   let elem = frame.elementStates.first(where: { $0.id == id }) {
                    let layout = StageLayout(viewport: viewport)
                    let rect = layout.rect(x: elem.x, y: elem.y, width: elem.width, height: elem.height)
                    let hasNotes = (elem.detail?.isEmpty == false)
                    let halfW: CGFloat = hasNotes ? 168 : 120
                    let pillX = min(max(halfW + 12, rect.midX), max(halfW + 12, viewport.width - halfW - 12))
                    let pillY = max(hasNotes ? 96 : 72, rect.minY - (hasNotes ? 34 : 18))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(color((elem.accent ?? .orange).rgb))
                                .frame(width: 6, height: 6)
                            Text(detail)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(color(theme.inkPrimary))
                                .lineLimit(1)
                        }
                        if let note = elem.detail, !note.isEmpty {
                            Text(note)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(color(theme.inkSecondary))
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: hasNotes ? 320 : 240, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, hasNotes ? 8 : 5)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(theme == .light ? Color(.sRGB, red: 0.99, green: 0.99, blue: 0.97, opacity: 0.96) : Color(.sRGB, red: 0.12, green: 0.14, blue: 0.19, opacity: 0.96))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(color((elem.accent ?? .orange).rgb, alpha: 0.55), lineWidth: 1)
                    )
                    .position(x: pillX, y: pillY)
                    .allowsHitTesting(false)
                }
            }
        }
        .onAppear {
            animator.step(frame: frame, dt: 0, snap: true)
        }
        .onChange(of: sceneEpoch) { _, _ in
            inspectedID = nil
            inspectedDetail = nil
            animator.reset()
            animator.step(frame: frame, dt: 0, snap: true)
        }
        .onChange(of: frame.time) { _, _ in
            animator.step(frame: frame, dt: dt, snap: frame.reducedMotion || !isPlaying)
        }
        .onChange(of: frame.stepIndex) { _, _ in
            animator.step(frame: frame, dt: dt, snap: frame.reducedMotion || !isPlaying)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private func handleTap(at point: CGPoint, viewport: CGSize) {
        let layout = StageLayout(viewport: viewport)
        for elem in frame.elementStates.reversed() where elem.kind != .arcLink && elem.kind != .flowPipe {
            let rect = layout.rect(x: elem.x, y: elem.y, width: elem.width, height: elem.height)
            guard rect.contains(point) else { continue }
            if inspectedID == elem.id {
                inspectedID = nil
                inspectedDetail = nil
                return
            }
            inspectedID = elem.id
            switch elem.kind {
            case .strip, .track:
                if !elem.items.isEmpty {
                    let frac = max(0, min(0.999, (point.x - rect.minX) / max(1, rect.width)))
                    let idx = Int(frac * CGFloat(elem.items.count))
                    inspectedDetail = "\(elem.label): [\(idx)] \(elem.items[idx])"
                } else {
                    inspectedDetail = elem.label
                }
            case .plot:
                if !elem.plotPoints.isEmpty {
                    let frac = max(0, min(1, (point.x - (rect.minX + 36)) / max(1, rect.width - 52)))
                    let idx = min(elem.plotPoints.count - 1, max(0, Int((frac * CGFloat(elem.plotPoints.count - 1)).rounded())))
                    let pt = elem.plotPoints[idx]
                    inspectedDetail = "\(elem.label): x=\(String(format: "%.2f", pt.x)), y=\(String(format: "%.2f", pt.y))"
                } else {
                    inspectedDetail = elem.label
                }
            case .matrix:
                let rCount = max(1, elem.rows)
                let cCount = max(1, elem.cols)
                let gridRect = CGRect(x: rect.minX + 14, y: rect.minY + 34, width: max(20, rect.width - 28), height: max(20, rect.height - 46))
                let col = min(cCount - 1, max(0, Int(((point.x - gridRect.minX) / max(1, gridRect.width)) * CGFloat(cCount))))
                let row = min(rCount - 1, max(0, Int(((point.y - gridRect.minY) / max(1, gridRect.height)) * CGFloat(rCount))))
                let flat = row * cCount + col
                if flat < elem.values.count {
                    inspectedDetail = "\(elem.label) [\(row),\(col)] = \(String(format: "%.2f", elem.values[flat]))"
                } else if flat < elem.items.count {
                    inspectedDetail = "\(elem.label) [\(row),\(col)] = \(elem.items[flat])"
                } else {
                    inspectedDetail = "\(elem.label) [\(row),\(col)]"
                }
            default:
                let extra = elem.badge ?? elem.subtitle ?? ""
                inspectedDetail = extra.isEmpty ? elem.label : "\(elem.label): \(extra)"
            }
            return
        }
        inspectedID = nil
        inspectedDetail = nil
    }

    private var accessibilitySummary: String {
        let names = frame.elementStates.map(\.label).prefix(6).joined(separator: ", ")
        return names.isEmpty ? "Interactive 2D diagram" : "Interactive 2D diagram showing \(names)"
    }

    /// Pure 2D anchor resolver matching the Canvas layout so floating callouts track elements cleanly.
    static func projectedAnchors(for frame: VisualizeEvaluatedFrame, viewport: CGSize) -> [String: VisualizePoint2D] {
        let layout = StageLayout(viewport: viewport)
        var out: [String: VisualizePoint2D] = [:]
        for elem in frame.elementStates where elem.kind != .arcLink && elem.kind != .flowPipe {
            let r = layout.rect(x: elem.x, y: elem.y, width: elem.width, height: elem.height)
            out[elem.id] = VisualizePoint2D(x: Double(r.midX), y: Double(r.minY + 12))
        }
        return out
    }

    // MARK: - Backdrop & Single-Path Batched Dot Grid

    private func drawBackdrop(ctx: inout GraphicsContext, size: CGSize) {
        let bgRect = CGRect(origin: .zero, size: size)
        ctx.fill(Path(bgRect), with: .color(color(theme.backdrop)))

        let dotColor = color(theme.inkSecondary, alpha: theme == .light ? 0.14 : 0.16)
        let spacing: CGFloat = 24
        var dots = Path()
        var y: CGFloat = 18
        while y < size.height {
            var x: CGFloat = 18
            while x < size.width {
                dots.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8))
                x += spacing
            }
            y += spacing
        }
        ctx.fill(dots, with: .color(dotColor))
    }

    // MARK: - Braun Stage Node

    private func drawStageNode(_ elem: VisualizeElementState, rect: CGRect, selected: Bool, ctx: inout GraphicsContext) {
        let alpha = selected ? 1.0 : (0.38 + elem.focusWeight * 0.62)
        let accentTone = elem.accent ?? .orange
        let cardColor = theme == .light ? color(VisualizeRGB(hex: 0xFFFFFF), alpha: alpha) : color(VisualizeRGB(hex: 0x1A1D24), alpha: alpha)
        let borderColor = (selected || elem.accentWeight > 0.2)
            ? color(accentTone.rgb, alpha: 0.95)
            : color(theme.contourEdge, alpha: 0.22 * alpha)

        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let path = shape.path(in: rect)

        let shadowRect = rect.offsetBy(dx: 0, dy: 3)
        ctx.fill(shape.path(in: shadowRect), with: .color(Color.black.opacity(theme == .light ? 0.06 * alpha : 0.25 * alpha)))
        ctx.fill(path, with: .color(cardColor))
        ctx.stroke(path, with: .color(borderColor), lineWidth: (selected || elem.accentWeight > 0.2) ? 2.0 : 1.0)

        let barRect = CGRect(x: rect.minX + 10, y: rect.minY + 14, width: 4, height: max(12, rect.height - 28))
        ctx.fill(Path(roundedRect: barRect, cornerRadius: 2), with: .color(color(accentTone.rgb, alpha: alpha)))

        let labelText = Text(elem.label)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundColor(color(theme.inkPrimary, alpha: alpha))
        ctx.draw(labelText, at: CGPoint(x: rect.minX + 24, y: rect.minY + 26), anchor: .leading)

        if let sub = elem.subtitle, !sub.isEmpty {
            let subText = Text(sub)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(subText, at: CGPoint(x: rect.minX + 24, y: rect.maxY - 24), anchor: .leading)
        }

        if let badge = elem.badge, !badge.isEmpty {
            let bw = CGFloat(max(44, badge.count * 7 + 16))
            let bRect = CGRect(x: rect.maxX - bw - 12, y: rect.minY + 12, width: bw, height: 22)
            ctx.fill(Path(roundedRect: bRect, cornerRadius: 6), with: .color(color(accentTone.rgb, alpha: 0.16 * alpha)))
            ctx.stroke(Path(roundedRect: bRect, cornerRadius: 6), with: .color(color(accentTone.rgb, alpha: 0.55 * alpha)), lineWidth: 1)
            let bText = Text(badge)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundColor(color(accentTone.rgb, alpha: alpha))
            ctx.draw(bText, at: CGPoint(x: bRect.midX, y: bRect.midY), anchor: .center)
        }
    }

    // MARK: - Braun Switchboard Strip (`strip`)

    private func drawStrip(_ elem: VisualizeElementState, rect: CGRect, selected: Bool, ctx: inout GraphicsContext) {
        let alpha = selected ? 1.0 : (0.38 + elem.focusWeight * 0.62)
        let accentTone = elem.accent ?? .orange
        let housing = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let housingFill = theme == .light ? color(VisualizeRGB(hex: 0xEAE8DF), alpha: alpha) : color(VisualizeRGB(hex: 0x1A1D24), alpha: alpha)
        ctx.fill(housing.path(in: rect), with: .color(housingFill))
        ctx.stroke(housing.path(in: rect), with: .color(selected ? color(accentTone.rgb, alpha: 0.9) : color(theme.contourEdge, alpha: 0.24 * alpha)), lineWidth: selected ? 1.8 : 1.0)

        let title = Text(elem.label)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundColor(color(theme.inkPrimary, alpha: alpha))
        ctx.draw(title, at: CGPoint(x: rect.minX + 14, y: rect.minY + 18), anchor: .leading)

        if let sub = elem.subtitle, !sub.isEmpty {
            let subText = Text(sub)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(subText, at: CGPoint(x: rect.maxX - 14, y: rect.minY + 18), anchor: .trailing)
        }

        let items = elem.items.isEmpty ? ["0", "1", "2", "3"] : elem.items
        let pad: CGFloat = 12
        let gap: CGFloat = 8
        let usableW = max(40, rect.width - pad * 2 - gap * CGFloat(max(0, items.count - 1)))
        let keyW = usableW / CGFloat(items.count)
        let keyH = max(34, rect.height - 46)
        let keyTop = rect.minY + 34

        for (idx, item) in items.enumerated() {
            let isActive = elem.activeIndex == idx
            let springDepress = (frame.reducedMotion || !isPlaying)
                ? (isActive ? 1.0 : 0.0)
                : animator.value(key: "strip:\(elem.id):\(idx)", defaultValue: isActive ? 1.0 : 0.0)
            let pressY = CGFloat(springDepress) * 3.0
            let keyRect = CGRect(x: rect.minX + pad + CGFloat(idx) * (keyW + gap), y: keyTop + pressY, width: keyW, height: keyH)

            let shadowH = max(0.5, 3.5 - pressY)
            let shadowRect = keyRect.offsetBy(dx: 0, dy: shadowH)
            ctx.fill(Path(roundedRect: shadowRect, cornerRadius: 8), with: .color(Color.black.opacity(0.14 * alpha)))

            let capBase = theme == .light ? color(VisualizeRGB(hex: 0xFAF9F5), alpha: alpha) : color(VisualizeRGB(hex: 0x252A34), alpha: alpha)
            ctx.fill(Path(roundedRect: keyRect, cornerRadius: 8), with: .color(capBase))
            if isActive {
                ctx.fill(Path(roundedRect: keyRect, cornerRadius: 8), with: .color(color(accentTone.rgb, alpha: 0.16 * alpha)))
            }
            ctx.stroke(
                Path(roundedRect: keyRect, cornerRadius: 8),
                with: .color(isActive ? color(accentTone.rgb, alpha: alpha) : color(theme.contourEdge, alpha: 0.22 * alpha)),
                lineWidth: isActive ? 1.8 : 1.0
            )

            let ledRect = CGRect(x: keyRect.maxX - 11, y: keyRect.minY + 6, width: 5, height: 5)
            ctx.fill(Path(ellipseIn: ledRect), with: .color(isActive ? color(accentTone.rgb, alpha: alpha) : color(theme.inkSecondary, alpha: 0.25 * alpha)))

            let txt = Text(item)
                .font(.system(size: 11.5, weight: isActive ? .bold : .semibold, design: .monospaced))
                .foregroundColor(color(theme.inkPrimary, alpha: alpha))
            ctx.draw(txt, at: CGPoint(x: keyRect.midX, y: keyRect.midY + 2), anchor: .center)
        }
    }

    // MARK: - Milled Ordered Track with Lift-Arc & Eviction Drop-Off (`track`)

    private func drawTrack(_ elem: VisualizeElementState, rect: CGRect, selected: Bool, ctx: inout GraphicsContext) {
        let alpha = selected ? 1.0 : (0.40 + elem.focusWeight * 0.60)
        let accentTone = elem.accent ?? .orange

        let rail = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let railFill = theme == .light ? color(VisualizeRGB(hex: 0xE6E4DC), alpha: alpha) : color(VisualizeRGB(hex: 0x181B22), alpha: alpha)
        ctx.fill(rail.path(in: rect), with: .color(railFill))
        ctx.stroke(rail.path(in: rect), with: .color(selected ? color(accentTone.rgb, alpha: 0.9) : color(theme.contourEdge, alpha: 0.24 * alpha)), lineWidth: selected ? 1.8 : 1.2)

        let title = Text(elem.label)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundColor(color(theme.inkPrimary, alpha: alpha))
        ctx.draw(title, at: CGPoint(x: rect.minX + 16, y: rect.minY + 18), anchor: .leading)

        if let sub = elem.subtitle, !sub.isEmpty {
            let subText = Text(sub)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(subText, at: CGPoint(x: rect.maxX - 16, y: rect.minY + 18), anchor: .trailing)
        }

        let guideY = rect.minY + 34 + (rect.height - 46) * 0.5
        var railLine = Path()
        railLine.move(to: CGPoint(x: rect.minX + 20, y: guideY))
        railLine.addLine(to: CGPoint(x: rect.maxX - 20, y: guideY))
        ctx.stroke(railLine, with: .color(color(theme.contourEdge, alpha: 0.16 * alpha)), lineWidth: 3)

        let items = elem.items.isEmpty ? ["0", "1", "2", "3"] : elem.items
        let pad: CGFloat = 18
        let gap: CGFloat = 14
        let usableW = max(60, rect.width - pad * 2 - gap * CGFloat(max(0, items.count - 1)))
        let slotW = usableW / CGFloat(items.count)
        let slotH = max(44, rect.height - 50)
        let slotTop = rect.minY + 36

        for idx in 0..<items.count {
            let socket = CGRect(x: rect.minX + pad + CGFloat(idx) * (slotW + gap), y: slotTop, width: slotW, height: slotH)
            ctx.fill(Path(roundedRect: socket, cornerRadius: 9), with: .color(Color.black.opacity(theme == .light ? 0.05 * alpha : 0.25 * alpha)))
            let slotTag = Text("#\(idx)")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: 0.5 * alpha))
            ctx.draw(slotTag, at: CGPoint(x: socket.minX + 8, y: socket.minY + 10), anchor: .leading)
        }

        let arcProgress = (frame.reducedMotion || !isPlaying) ? 0.5 : VisualizeMotionMath.easeInOut(min(1.0, frame.stepProgress * 1.45))
        for (idx, item) in items.enumerated() {
            let isPromoted = elem.promotedIndex == idx
            let isActive = elem.activeIndex == idx
            let liftY = isPromoted ? CGFloat(VisualizeMotionMath.liftArcOffset(progress: arcProgress, peakHeight: 34)) : 0
            let tileRect = CGRect(
                x: rect.minX + pad + CGFloat(idx) * (slotW + gap),
                y: slotTop + liftY,
                width: slotW,
                height: slotH
            )

            let shadowOffset = 3.0 + abs(liftY) * 0.45
            ctx.fill(
                Path(roundedRect: tileRect.offsetBy(dx: 0, dy: shadowOffset), cornerRadius: 9),
                with: .color(Color.black.opacity((isPromoted ? 0.18 : 0.10) * alpha))
            )

            let tileFill = theme == .light ? color(VisualizeRGB(hex: 0xFAF9F4), alpha: alpha) : color(VisualizeRGB(hex: 0x262B36), alpha: alpha)
            ctx.fill(Path(roundedRect: tileRect, cornerRadius: 9), with: .color(tileFill))
            ctx.stroke(
                Path(roundedRect: tileRect, cornerRadius: 9),
                with: .color((isActive || isPromoted) ? color(accentTone.rgb, alpha: alpha) : color(theme.contourEdge, alpha: 0.25 * alpha)),
                lineWidth: (isActive || isPromoted) ? 2.0 : 1.0
            )

            let txt = Text(item)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundColor(color(theme.inkPrimary, alpha: alpha))
            ctx.draw(txt, at: CGPoint(x: tileRect.midX, y: tileRect.midY), anchor: .center)

            if idx == 0, let head = elem.headLabel, !head.isEmpty {
                let tag = Text(head)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(color(VisualizeTone.teal.rgb, alpha: alpha))
                ctx.draw(tag, at: CGPoint(x: tileRect.maxX - 8, y: tileRect.minY + 10), anchor: .trailing)
            } else if idx == items.count - 1, let tail = elem.tailLabel, !tail.isEmpty {
                let tag = Text(tail)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundColor(color(VisualizeTone.ember.rgb, alpha: alpha))
                ctx.draw(tag, at: CGPoint(x: tileRect.maxX - 8, y: tileRect.minY + 10), anchor: .trailing)
            }
        }

        if let evicted = elem.evictedLabel, !evicted.isEmpty {
            let dropU = (frame.reducedMotion || !isPlaying) ? 0.55 : VisualizeMotionMath.easeIn(min(1.0, frame.stepProgress * 1.25))
            let dropX = rect.maxX + 10 + CGFloat(dropU) * 28
            let dropY = slotTop + CGFloat(dropU) * 34
            let evRect = CGRect(x: dropX, y: dropY, width: min(64, slotW * 0.55), height: slotH * 0.72)
            let fade = max(0.25, 1.0 - dropU * 0.68) * alpha

            ctx.drawLayer { layer in
                layer.translateBy(x: evRect.midX, y: evRect.midY)
                layer.rotate(by: .radians(0.18 + dropU * 0.34))
                let local = CGRect(x: -evRect.width * 0.5, y: -evRect.height * 0.5, width: evRect.width, height: evRect.height)
                layer.fill(Path(roundedRect: local, cornerRadius: 8), with: .color(color(VisualizeTone.ember.rgb, alpha: 0.18 * fade)))
                layer.stroke(Path(roundedRect: local, cornerRadius: 8), with: .color(color(VisualizeTone.ember.rgb, alpha: 0.9 * fade)), lineWidth: 1.6)
                let label = Text(evicted)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(color(VisualizeTone.ember.rgb, alpha: fade))
                layer.draw(label, at: .zero, anchor: .center)
            }
        }
    }

    // MARK: - Live Interactive 2D Plot (`plot`)

    private func drawPlot(_ elem: VisualizeElementState, rect: CGRect, selected: Bool, ctx: inout GraphicsContext) {
        let alpha = selected ? 1.0 : (0.42 + elem.focusWeight * 0.58)
        let accentTone = elem.accent ?? .orange
        let cardColor = theme == .light ? color(VisualizeRGB(hex: 0xFFFFFF), alpha: alpha) : color(VisualizeRGB(hex: 0x181C24), alpha: alpha)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ctx.fill(shape.path(in: rect), with: .color(cardColor))
        ctx.stroke(shape.path(in: rect), with: .color(selected ? color(accentTone.rgb, alpha: 0.9) : color(theme.contourEdge, alpha: 0.24 * alpha)), lineWidth: selected ? 1.8 : 1.0)

        let title = Text(elem.label)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundColor(color(theme.inkPrimary, alpha: alpha))
        ctx.draw(title, at: CGPoint(x: rect.minX + 14, y: rect.minY + 16), anchor: .leading)

        if let sub = elem.subtitle, !sub.isEmpty {
            let subText = Text(sub)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(subText, at: CGPoint(x: rect.maxX - 14, y: rect.minY + 16), anchor: .trailing)
        }

        let plotRect = CGRect(
            x: rect.minX + 36,
            y: rect.minY + 30,
            width: max(40, rect.width - 52),
            height: max(30, rect.height - 52)
        )
        let gridFill = theme == .light ? color(VisualizeRGB(hex: 0xF5F4EE), alpha: alpha) : color(VisualizeRGB(hex: 0x12151C), alpha: alpha)
        ctx.fill(Path(roundedRect: plotRect, cornerRadius: 6), with: .color(gridFill))

        // Subtle gridlines and zero axis
        var grid = Path()
        for step in 1..<4 {
            let frac = CGFloat(step) / 4.0
            let gx = plotRect.minX + plotRect.width * frac
            let gy = plotRect.minY + plotRect.height * frac
            grid.move(to: CGPoint(x: gx, y: plotRect.minY))
            grid.addLine(to: CGPoint(x: gx, y: plotRect.maxY))
            grid.move(to: CGPoint(x: plotRect.minX, y: gy))
            grid.addLine(to: CGPoint(x: plotRect.maxX, y: gy))
        }
        ctx.stroke(grid, with: .color(color(theme.contourEdge, alpha: 0.12 * alpha)), lineWidth: 0.8)

        if elem.yMin < 0 && elem.yMax > 0 {
            let zeroFrac = CGFloat((0 - elem.yMin) / max(1e-6, elem.yMax - elem.yMin))
            let zy = plotRect.maxY - zeroFrac * plotRect.height
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: plotRect.minX, y: zy))
            zeroLine.addLine(to: CGPoint(x: plotRect.maxX, y: zy))
            ctx.stroke(zeroLine, with: .color(color(theme.contourEdge, alpha: 0.28 * alpha)), lineWidth: 1.0)
        }

        // Smooth evaluated curve
        let pts = elem.plotPoints
        if pts.count >= 2 {
            let dx = max(1e-6, elem.xMax - elem.xMin)
            let dy = max(1e-6, elem.yMax - elem.yMin)
            func mapPoint(_ p: VisualizePoint2D) -> CGPoint {
                let nx = max(0, min(1, (p.x - elem.xMin) / dx))
                let ny = max(0, min(1, (p.y - elem.yMin) / dy))
                return CGPoint(
                    x: plotRect.minX + CGFloat(nx) * plotRect.width,
                    y: plotRect.maxY - CGFloat(ny) * plotRect.height
                )
            }
            var curve = Path()
            var area = Path()
            let firstPt = mapPoint(pts[0])
            curve.move(to: firstPt)
            area.move(to: CGPoint(x: firstPt.x, y: plotRect.maxY))
            area.addLine(to: firstPt)
            for i in 1..<pts.count {
                let p = mapPoint(pts[i])
                curve.addLine(to: p)
                area.addLine(to: p)
            }
            let lastPt = mapPoint(pts[pts.count - 1])
            area.addLine(to: CGPoint(x: lastPt.x, y: plotRect.maxY))
            area.closeSubpath()

            ctx.fill(area, with: .color(color(accentTone.rgb, alpha: 0.12 * alpha)))
            ctx.stroke(curve, with: .color(color(accentTone.rgb, alpha: 0.95 * alpha)), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))

            // Animated live sample indicator gliding along the curve
            let probePhase = (frame.reducedMotion || !isPlaying)
                ? 0.55
                : (frame.time * max(0.18, abs(elem.rate) * 0.22)).truncatingRemainder(dividingBy: 1.0)
            let sampleIdx = min(pts.count - 1, max(0, Int((probePhase * Double(pts.count - 1)).rounded())))
            let probePt = mapPoint(pts[sampleIdx])
            ctx.fill(Path(ellipseIn: CGRect(x: probePt.x - 6, y: probePt.y - 6, width: 12, height: 12)), with: .color(color(accentTone.rgb, alpha: 0.24 * alpha)))
            ctx.fill(Path(ellipseIn: CGRect(x: probePt.x - 3.2, y: probePt.y - 3.2, width: 6.4, height: 6.4)), with: .color(color(accentTone.rgb, alpha: alpha)))
        }

        if let xLabel = elem.xLabel, !xLabel.isEmpty {
            let txt = Text(xLabel)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(txt, at: CGPoint(x: plotRect.midX, y: rect.maxY - 9), anchor: .center)
        }
        if let yLabel = elem.yLabel, !yLabel.isEmpty {
            let txt = Text(yLabel)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundColor(color(theme.inkSecondary, alpha: alpha))
            ctx.draw(txt, at: CGPoint(x: rect.minX + 18, y: plotRect.midY), anchor: .center)
        }
    }

    // MARK: - Tactile 2D Matrix / Attention Heatmap (`matrix`)

    private func drawMatrix(_ elem: VisualizeElementState, rect: CGRect, selected: Bool, ctx: inout GraphicsContext) {
        let alpha = selected ? 1.0 : (0.42 + elem.focusWeight * 0.58)
        let accentTone = elem.accent ?? .cobalt
        let housing = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill = theme == .light ? color(VisualizeRGB(hex: 0xEAE8DF), alpha: alpha) : color(VisualizeRGB(hex: 0x1A1D24), alpha: alpha)
        ctx.fill(housing.path(in: rect), with: .color(fill))
        ctx.stroke(housing.path(in: rect), with: .color(selected ? color(accentTone.rgb, alpha: 0.9) : color(theme.contourEdge, alpha: 0.24 * alpha)), lineWidth: selected ? 1.8 : 1.0)

        let title = Text(elem.label)
            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
            .foregroundColor(color(theme.inkPrimary, alpha: alpha))
        ctx.draw(title, at: CGPoint(x: rect.minX + 14, y: rect.minY + 17), anchor: .leading)

        let rows = max(1, elem.rows)
        let cols = max(1, elem.cols)
        let pad: CGFloat = 12
        let gap: CGFloat = 5
        let gridTop = rect.minY + 32
        let usableW = max(24, rect.width - pad * 2 - gap * CGFloat(max(0, cols - 1)))
        let usableH = max(24, rect.height - 44 - gap * CGFloat(max(0, rows - 1)))
        let cellW = usableW / CGFloat(cols)
        let cellH = usableH / CGFloat(rows)

        let maxVal = max(0.001, elem.values.map { abs($0) }.max() ?? 1.0)
        for r in 0..<rows {
            for c in 0..<cols {
                let idx = r * cols + c
                let cellRect = CGRect(
                    x: rect.minX + pad + CGFloat(c) * (cellW + gap),
                    y: gridTop + CGFloat(r) * (cellH + gap),
                    width: cellW,
                    height: cellH
                )
                let rawVal = idx < elem.values.count ? elem.values[idx] : 0.0
                let weight = min(1.0, max(0.0, abs(rawVal) / maxVal))
                let isActive = elem.activeIndex == idx
                let baseCell = theme == .light ? color(VisualizeRGB(hex: 0xFAF9F4), alpha: alpha) : color(VisualizeRGB(hex: 0x252A34), alpha: alpha)
                ctx.fill(Path(roundedRect: cellRect, cornerRadius: 6), with: .color(baseCell))
                ctx.fill(Path(roundedRect: cellRect, cornerRadius: 6), with: .color(color(accentTone.rgb, alpha: (0.08 + weight * 0.52) * alpha)))
                ctx.stroke(
                    Path(roundedRect: cellRect, cornerRadius: 6),
                    with: .color(isActive ? color(VisualizeTone.orange.rgb, alpha: alpha) : color(theme.contourEdge, alpha: 0.2 * alpha)),
                    lineWidth: isActive ? 2.0 : 0.9
                )

                let cellText: String
                if idx < elem.items.count, !elem.items[idx].isEmpty {
                    cellText = elem.items[idx]
                } else if idx < elem.values.count {
                    cellText = String(format: "%.2f", rawVal)
                } else {
                    cellText = ""
                }
                if !cellText.isEmpty {
                    let txt = Text(cellText)
                        .font(.system(size: min(11, max(8.5, cellH * 0.34)), weight: isActive ? .bold : .semibold, design: .monospaced))
                        .foregroundColor(color(theme.inkPrimary, alpha: alpha))
                    ctx.draw(txt, at: CGPoint(x: cellRect.midX, y: cellRect.midY), anchor: .center)
                }
            }
        }
    }

    // MARK: - Single-Active-Thread Bezier Arc (`arcLink`)

    private func drawArcLink(
        _ elem: VisualizeElementState,
        rects: [String: CGRect],
        layout: StageLayout,
        ctx: inout GraphicsContext
    ) {
        guard let fromBase = elem.from?.split(separator: ":").first.map(String.init),
              let toBase = elem.to?.split(separator: ":").first.map(String.init),
              let fromRect = rects[fromBase],
              let toRect = rects[toBase] else {
            return
        }
        let goingDown = toRect.midY >= fromRect.midY
        guard let fromPt = resolvePort(elem.from, rects: rects, elements: frame.elementStates, preferBottom: goingDown),
              let toPt = resolvePort(elem.to, rects: rects, elements: frame.elementStates, preferBottom: !goingDown) else {
            return
        }
        let alpha = 0.32 + elem.focusWeight * 0.68
        let accentTone = elem.accent ?? elem.tone
        let bow = CGFloat(elem.laneOffset == 0 ? 48 : elem.laneOffset) * layout.scale * (goingDown ? 1 : -1)
        let c1 = CGPoint(x: fromPt.x, y: fromPt.y + bow)
        let c2 = CGPoint(x: toPt.x, y: toPt.y - bow)

        var path = Path()
        path.move(to: fromPt)
        path.addCurve(to: toPt, control1: c1, control2: c2)

        ctx.stroke(path, with: .color(color(accentTone.rgb, alpha: 0.85 * alpha)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

        ctx.fill(Path(ellipseIn: CGRect(x: fromPt.x - 4, y: fromPt.y - 4, width: 8, height: 8)), with: .color(color(accentTone.rgb, alpha: alpha)))
        ctx.fill(Path(ellipseIn: CGRect(x: toPt.x - 4.5, y: toPt.y - 4.5, width: 9, height: 9)), with: .color(color(accentTone.rgb, alpha: alpha)))

        let u = (frame.reducedMotion || !isPlaying)
            ? 0.52
            : (frame.time * max(0.3, abs(elem.rate) * 0.55)).truncatingRemainder(dividingBy: 1.0)
        let t = elem.rate >= 0 ? u : (1.0 - u)
        let beadPt = cubicBezier(p0: fromPt, p1: c1, p2: c2, p3: toPt, t: CGFloat(t))
        ctx.fill(Path(ellipseIn: CGRect(x: beadPt.x - 6, y: beadPt.y - 6, width: 12, height: 12)), with: .color(color(accentTone.rgb, alpha: 0.28 * alpha)))
        ctx.fill(Path(ellipseIn: CGRect(x: beadPt.x - 3.5, y: beadPt.y - 3.5, width: 7, height: 7)), with: .color(color(accentTone.rgb, alpha: alpha)))
    }

    // MARK: - Bidirectional Packet Pipe (`flowPipe`)

    private func drawFlowPipe(
        _ elem: VisualizeElementState,
        rects: [String: CGRect],
        layout: StageLayout,
        ctx: inout GraphicsContext
    ) {
        guard let fromID = elem.from?.split(separator: ":").first.map(String.init),
              let toID = elem.to?.split(separator: ":").first.map(String.init),
              let fromRect = rects[fromID],
              let toRect = rects[toID] else {
            return
        }
        let alpha = 0.34 + elem.focusWeight * 0.66
        let accentTone = elem.accent ?? elem.tone
        let dx = toRect.midX - fromRect.midX
        let dy = toRect.midY - fromRect.midY
        let start: CGPoint
        let end: CGPoint
        if abs(dx) >= abs(dy) {
            let goingRight = dx >= 0
            start = CGPoint(x: goingRight ? fromRect.maxX : fromRect.minX, y: fromRect.midY)
            end = CGPoint(x: goingRight ? toRect.minX : toRect.maxX, y: toRect.midY)
        } else {
            let goingDown = dy >= 0
            start = CGPoint(x: fromRect.midX, y: goingDown ? fromRect.maxY : fromRect.minY)
            end = CGPoint(x: toRect.midX, y: goingDown ? toRect.minY : toRect.maxY)
        }

        var conduit = Path()
        conduit.move(to: start)
        conduit.addLine(to: end)
        ctx.stroke(conduit, with: .color(color(theme.contourEdge, alpha: 0.18 * alpha)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        ctx.stroke(conduit, with: .color(color(accentTone.rgb, alpha: 0.55 * alpha)), style: StrokeStyle(lineWidth: 2, lineCap: .round))

        let speed = abs(elem.rate) * 0.45
        let beadCount = 3
        for i in 0..<beadCount {
            let phase = (frame.reducedMotion || !isPlaying)
                ? (Double(i) + 0.5) / Double(beadCount)
                : (frame.time * max(0.25, speed) + Double(i) / Double(beadCount)).truncatingRemainder(dividingBy: 1.0)
            let u = CGFloat(elem.rate >= 0 ? phase : (1.0 - phase))
            let pt = CGPoint(x: start.x + (end.x - start.x) * u, y: start.y + (end.y - start.y) * u)
            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)), with: .color(color(accentTone.rgb, alpha: alpha)))
        }
    }

    // MARK: - Port & Geometry Helpers

    private func resolvePort(
        _ ref: String?,
        rects: [String: CGRect],
        elements: [VisualizeElementState],
        preferBottom: Bool
    ) -> CGPoint? {
        guard let ref else { return nil }
        let parts = ref.split(separator: ":", maxSplits: 1).map(String.init)
        guard let baseID = parts.first, let rect = rects[baseID] else { return nil }
        let y = preferBottom ? rect.maxY : rect.minY
        if parts.count == 2, let slotIdx = Int(parts[1]),
           let elem = elements.first(where: { $0.id == baseID }),
           !elem.items.isEmpty {
            let clamped = min(elem.items.count - 1, max(0, slotIdx))
            let frac = (CGFloat(clamped) + 0.5) / CGFloat(elem.items.count)
            return CGPoint(x: rect.minX + 14 + (rect.width - 28) * frac, y: y)
        }
        return CGPoint(x: rect.midX, y: y)
    }

    private func cubicBezier(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint, t: CGFloat) -> CGPoint {
        let u = 1 - t
        let tt = t * t
        let uu = u * u
        let uuu = uu * u
        let ttt = tt * t
        let x = uuu * p0.x + 3 * uu * t * p1.x + 3 * u * tt * p2.x + ttt * p3.x
        let y = uuu * p0.y + 3 * uu * t * p1.y + 3 * u * tt * p2.y + ttt * p3.y
        return CGPoint(x: x, y: y)
    }

    private func color(_ rgb: VisualizeRGB, alpha: Double = 1.0) -> Color {
        Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: alpha)
    }

    private struct StageLayout {
        let scale: CGFloat
        let originX: CGFloat
        let originY: CGFloat

        init(viewport: CGSize) {
            let safeW = max(320, viewport.width)
            let safeH = max(240, viewport.height)
            let sx = safeW / CGFloat(VisualizeEngineCView.virtualWidth)
            let sy = safeH / CGFloat(VisualizeEngineCView.virtualHeight)
            self.scale = min(sx, sy)
            self.originX = (safeW - CGFloat(VisualizeEngineCView.virtualWidth) * scale) * 0.5
            self.originY = (safeH - CGFloat(VisualizeEngineCView.virtualHeight) * scale) * 0.5
        }

        func rect(x: Double, y: Double, width: Double, height: Double) -> CGRect {
            CGRect(
                x: originX + CGFloat(x) * scale,
                y: originY + CGFloat(y) * scale,
                width: CGFloat(width) * scale,
                height: CGFloat(height) * scale
            )
        }
    }
}

/// Analytical spring state cache for Engine C tactile keycap transitions (updated strictly outside Canvas).
@MainActor
private final class EngineCSpringAnimator {
    private var states: [String: VisualizeMotionMath.SpringState] = [:]

    func reset() {
        states.removeAll()
    }

    func step(frame: VisualizeEvaluatedFrame, dt: Double, snap: Bool) {
        for elem in frame.elementStates where elem.kind == .strip {
            for idx in 0..<elem.items.count {
                let key = "strip:\(elem.id):\(idx)"
                let target = (elem.activeIndex == idx) ? 1.0 : 0.0
                if snap {
                    states[key] = VisualizeMotionMath.SpringState(value: target, velocity: 0)
                } else if dt > 0 {
                    let cur = states[key] ?? VisualizeMotionMath.SpringState(value: target, velocity: 0)
                    states[key] = VisualizeMotionMath.stepSpring(cur, target: target, dt: dt, stiffness: 280, dampingRatio: 0.78)
                }
            }
        }
    }

    func value(key: String, defaultValue: Double) -> Double {
        states[key]?.value ?? defaultValue
    }
}
