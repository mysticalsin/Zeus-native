import SwiftUI
import ZeusCore

// The Zeus Live cursor layer. No shadows and no blur glow: depth comes from a two-tone rim, a 1 pt inner dark
// line at 60% and a 1 pt outer light line at 85% (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 3), which reads on any
// wallpaper and any window.

enum LiveRimStyle {
    static let innerDark = Color.black.opacity(0.6)
    static let outerLight = Color.white.opacity(0.85)
}

/// A shape with the two-tone rim. `hollow` keeps the rim and drops the fill (the frozen cursor after a takeover).
struct LiveRimmedShape<S: Shape>: View {
    let shape: S
    var fill: Color = Theme.bolt
    var hollow = false

    var body: some View {
        ZStack {
            shape.stroke(LiveRimStyle.outerLight, lineWidth: 3)
            if !hollow { shape.fill(fill) }
            shape.stroke(LiveRimStyle.innerDark, lineWidth: 1)
        }
    }
}

/// The cursor arrow: tip at the origin of its frame.
struct LiveArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY * 0.86))
        path.addLine(to: CGPoint(x: rect.maxX * 0.3, y: rect.maxY * 0.66))
        path.addLine(to: CGPoint(x: rect.maxX * 0.52, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX * 0.7, y: rect.maxY * 0.92))
        path.addLine(to: CGPoint(x: rect.maxX * 0.5, y: rect.maxY * 0.6))
        path.addLine(to: CGPoint(x: rect.maxX * 0.92, y: rect.maxY * 0.6))
        path.closeSubpath()
        return path
    }
}

/// The edge rim for the HID tier: real pointer input is being posted. Light outer, accent middle, dark inner.
struct LiveHIDRimView: View {
    var body: some View {
        ZStack {
            Rectangle().strokeBorder(LiveRimStyle.outerLight, lineWidth: 1)
            Rectangle().inset(by: 1).strokeBorder(Theme.bolt, lineWidth: 2)
            Rectangle().inset(by: 3).strokeBorder(LiveRimStyle.innerDark, lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Draws the cursor, its effects and the HID rim for one display. `screenFrame` is that display in global AppKit points.
struct LiveCursorLayer: View {
    let visuals: LiveCursorVisuals
    let screenFrame: CGRect
    static let arrowSize = CGSize(width: 16, height: 22)

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if visuals.isActive {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !visuals.isAnimating)) { _ in
                    cursorContent(atMs: LiveCursorVisuals.nowMs())
                }
            }
            if visuals.hidTier { LiveHIDRimView() }
        }
        .frame(width: screenFrame.width, height: screenFrame.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func cursorOpacity(atMs timeMs: Double) -> Double {
        let elapsed = timeMs - visuals.glideStartMs
        if visuals.isDisplayJump {
            return elapsed < 80 ? max(1 - elapsed / 80, 0) : min((elapsed - 80) / 80, 1)
        }
        if visuals.glide.isReduced, visuals.glide.crossFadeMs > 0, visuals.plan != nil {
            return min(max(elapsed / Double(visuals.glide.crossFadeMs), 0), 1)
        }
        return 1
    }

    @ViewBuilder
    private func cursorContent(atMs timeMs: Double) -> some View {
        let position = local(visuals.position(atMs: timeMs))
        let elapsed = timeMs - visuals.glideStartMs
        let sinceArrival = elapsed - Double(visuals.glide.durationMs)
        ZStack(alignment: .topLeading) {
            if let plan = visuals.plan, sinceArrival >= 0 {
                effects(plan: plan, at: position, sinceArrivalMs: sinceArrival)
            }
            LiveRimmedShape(shape: LiveArrowShape(), hollow: visuals.isHollow)
                .frame(width: Self.arrowSize.width, height: Self.arrowSize.height)
                .offset(x: position.x, y: position.y)
        }
        .opacity(visuals.opacity * cursorOpacity(atMs: timeMs))
        .animation(Motion.reducible(.easeOut(duration: 0.2)), value: visuals.opacity)
    }

    @ViewBuilder
    private func effects(plan: LiveCursorPlan, at position: CGPoint, sinceArrivalMs: Double) -> some View {
        // Arrival pulse: one ring, 1.0 to 1.6 over 180 ms.
        if let pulse = plan.arrivalPulse, sinceArrivalMs < Double(pulse.durationMs) {
            let scale = pulse.scale(atMs: sinceArrivalMs)
            LiveRimmedShape(shape: Circle(), fill: .clear, hollow: true)
                .frame(width: 22 * scale, height: 22 * scale)
                .opacity(1 - sinceArrivalMs / Double(pulse.durationMs))
                .offset(x: position.x - 11 * scale, y: position.y - 11 * scale)
        }
        // Reduce Motion: a still ring for 400 ms instead of the pulse and the ripples.
        if plan.staticRing, sinceArrivalMs < Double(visuals.glide.staticRingMs) {
            LiveRimmedShape(shape: Circle(), fill: .clear, hollow: true)
                .frame(width: 26, height: 26)
                .offset(x: position.x - 13, y: position.y - 13)
        }
        ForEach(Array(plan.ripples.enumerated()), id: \.offset) { _, ripple in
            let diameter = ripple.diameter(atMs: sinceArrivalMs)
            let progress = (sinceArrivalMs - Double(ripple.startMs)) / Double(ripple.durationMs)
            if sinceArrivalMs >= Double(ripple.startMs), progress < 1.4 {
                LiveRimmedShape(shape: Circle(), fill: Theme.bolt.opacity(0.35))
                    .frame(width: diameter, height: diameter)
                    .opacity(max(1 - max(progress, 0) * 0.7, 0))
                    .offset(x: position.x - diameter / 2, y: position.y - diameter / 2)
            }
        }
        if plan.showsCornerTick, sinceArrivalMs < 400 {
            LiveRimmedShape(shape: Rectangle(), fill: Theme.bolt)
                .frame(width: 6, height: 6)
                .offset(x: position.x + 16, y: position.y - 3)
        }
        if let caret = plan.caret, sinceArrivalMs < 2_500 {
            let origin = local(CGPoint(x: caret.minX, y: caret.maxY))
            LiveRimmedShape(shape: Rectangle(), fill: Theme.bolt)
                .frame(width: LiveCursorPlanner.caretWidth, height: caret.height)
                .offset(x: origin.x, y: origin.y)
        }
        if plan.lockGlyph, sinceArrivalMs < 2_500 {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.bolt)
                .padding(3)
                .background(Circle().fill(LiveRimStyle.innerDark))
                .overlay(Circle().strokeBorder(LiveRimStyle.outerLight, lineWidth: 1))
                .offset(x: position.x + 14, y: position.y + 14)
        }
        if let chevrons = plan.scrollChevrons, sinceArrivalMs < 500 {
            VStack(spacing: -4) {
                ForEach(0..<chevrons.count, id: \.self) { _ in
                    Image(systemName: chevrons.direction == .down ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Theme.bolt)
                }
            }
            .padding(3)
            .background(Capsule().fill(LiveRimStyle.innerDark))
            .overlay(Capsule().strokeBorder(LiveRimStyle.outerLight, lineWidth: 1))
            .opacity(1 - sinceArrivalMs / 500)
            .offset(x: position.x + 18, y: position.y + (chevrons.direction == .down ? 14 : -14))
        }
        if let trail = plan.dragTrail, sinceArrivalMs < Double(trail.fadeAfterDropMs) {
            let from = local(trail.from)
            Path { path in
                path.move(to: from)
                path.addLine(to: position)
            }
            .stroke(Theme.bolt, lineWidth: trail.width)
            .opacity(1 - sinceArrivalMs / Double(trail.fadeAfterDropMs))
            if trail.sourceSquare {
                LiveRimmedShape(shape: Rectangle(), fill: .clear, hollow: true)
                    .frame(width: 8, height: 8)
                    .offset(x: from.x - 4, y: from.y - 4)
            }
        }
    }
}
