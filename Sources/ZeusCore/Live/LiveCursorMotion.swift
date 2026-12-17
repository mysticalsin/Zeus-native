import CoreGraphics
import Foundation

// The Zeus cursor's motion, as pure math (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 3).
// Positions are in whatever space the caller uses (the overlay uses global AppKit points). Times are milliseconds.
// Nothing here moves the system pointer and nothing here draws.

/// How the cursor travels. The speed decides whether an action waits for the glide.
public enum LiveCursorSpeed: String, CaseIterable, Sendable {
    case watch, standard, fastest

    public var title: String {
        switch self {
        case .watch: "Watch"
        case .standard: "Default"
        case .fastest: "Fastest"
        }
    }

    /// The stored value of a settings key; anything unknown is the default speed.
    public init(storedValue: String?) {
        self = LiveCursorSpeed(rawValue: storedValue ?? "") ?? .standard
    }

    /// A glide over this many points or more takes the longest time of its speed.
    public static let referenceDistance = 1_600.0

    private var glideRangeMs: (shortest: Int, longest: Int) {
        switch self {
        case .watch: (450, 900)
        case .standard: (140, 240)
        case .fastest: (0, 80)
        }
    }

    public func glideMs(distance: Double) -> Int {
        let range = glideRangeMs
        let fraction = min(max(distance / Self.referenceDistance, 0), 1)
        return range.shortest + Int((Double(range.longest - range.shortest) * fraction).rounded())
    }

    /// A pause on the target before the action in Watch.
    public var dwellMs: Int { self == .watch ? 150 : 0 }

    /// In Default the action fires on commit and the cursor finishes within this long after it.
    public var finishAfterCommitMs: Int { self == .standard ? 60 : 0 }

    /// How long an action waits for the cursor. Only Watch waits; Default and Fastest never delay an action.
    /// Reduce Motion has no glide to wait for, but Watch keeps its dwell.
    public func actionDelayMs(glideMs: Int, reduceMotion: Bool) -> Int {
        guard self == .watch else { return 0 }
        return (reduceMotion ? 0 : glideMs) + dwellMs
    }
}

/// One glide: a quadratic bezier with ease-out cubic timing and no overshoot.
public struct LiveGlide: Equatable, Sendable {
    public var from: CGPoint
    public var control: CGPoint
    public var to: CGPoint
    public var durationMs: Int
    /// How far the curve itself bulges from the straight line at its middle: 8% of the distance, at most 60 pt.
    public var bulge: Double
    /// The fading streak a Fastest teleport leaves behind.
    public var streakMs: Int
    /// Reduce Motion: the cursor cross-fades instead of travelling, then a static ring shows.
    public var crossFadeMs: Int
    public var staticRingMs: Int
    public var isReduced: Bool

    public struct Sample: Equatable, Sendable {
        public var point: CGPoint
        /// Points per millisecond.
        public var velocity: CGPoint
    }

    public init(from: CGPoint, control: CGPoint, to: CGPoint, durationMs: Int, bulge: Double, streakMs: Int, crossFadeMs: Int,
                staticRingMs: Int, isReduced: Bool) {
        self.from = from
        self.control = control
        self.to = to
        self.durationMs = durationMs
        self.bulge = bulge
        self.streakMs = streakMs
        self.crossFadeMs = crossFadeMs
        self.staticRingMs = staticRingMs
        self.isReduced = isReduced
    }

    public static let maxBulge = 60.0
    public static let bulgeFraction = 0.08

    /// `entryVelocity` (points per millisecond) continues a glide that was cut: the new curve leaves at that velocity.
    public static func plan(from: CGPoint, to: CGPoint, speed: LiveCursorSpeed, entryVelocity: CGPoint? = nil,
                            reduceMotion: Bool) -> LiveGlide {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let distance = hypot(dx, dy)
        if reduceMotion {
            return LiveGlide(from: from, control: to, to: to, durationMs: 0, bulge: 0, streakMs: 0, crossFadeMs: 100,
                             staticRingMs: 400, isReduced: true)
        }
        let duration = speed.glideMs(distance: distance)
        let bulge = min(bulgeFraction * distance, maxBulge)
        let control: CGPoint
        if let entryVelocity {
            // B'(0) = 6 (C - P0) / D for ease-out cubic timing, so this control point leaves at `entryVelocity`.
            control = CGPoint(x: from.x + entryVelocity.x * Double(duration) / 6, y: from.y + entryVelocity.y * Double(duration) / 6)
        } else if distance > 0 {
            // The curve's middle sits half way to the control point, so the control point is twice the bulge out.
            let normal = CGPoint(x: -dy / distance, y: dx / distance)
            control = CGPoint(x: from.x + dx / 2 + normal.x * bulge * 2, y: from.y + dy / 2 + normal.y * bulge * 2)
        } else {
            control = from
        }
        return LiveGlide(from: from, control: control, to: to, durationMs: duration, bulge: bulge,
                         streakMs: speed == .fastest ? 100 : 0, crossFadeMs: 0, staticRingMs: 0, isReduced: false)
    }

    public func sample(atMs milliseconds: Double) -> Sample {
        guard durationMs > 0 else { return Sample(point: to, velocity: .zero) }
        let progress = min(max(milliseconds / Double(durationMs), 0), 1)
        let eased = 1 - pow(1 - progress, 3)
        let easedRate = 3 * pow(1 - progress, 2)
        let u = 1 - eased
        let point = CGPoint(
            x: u * u * from.x + 2 * u * eased * control.x + eased * eased * to.x,
            y: u * u * from.y + 2 * u * eased * control.y + eased * eased * to.y)
        let slopeX = 2 * u * (control.x - from.x) + 2 * eased * (to.x - control.x)
        let slopeY = 2 * u * (control.y - from.y) + 2 * eased * (to.y - control.y)
        let perMs = easedRate / Double(durationMs)
        return Sample(point: point, velocity: CGPoint(x: slopeX * perMs, y: slopeY * perMs))
    }

    /// A new glide from where this one is, leaving at the velocity it has, so the cursor never jumps or stalls.
    public func retargeted(atMs milliseconds: Double, to target: CGPoint, speed: LiveCursorSpeed) -> LiveGlide {
        let now = sample(atMs: milliseconds)
        return LiveGlide.plan(from: now.point, to: target, speed: speed, entryVelocity: now.velocity, reduceMotion: isReduced)
    }

    /// Points along the path, one per frame. Reduce Motion has none.
    public func pathSamples(frameMs: Int) -> [CGPoint] {
        guard !isReduced, durationMs > 0, frameMs > 0 else { return [] }
        var points: [CGPoint] = []
        var time = 0
        while time < durationMs {
            points.append(sample(atMs: Double(time)).point)
            time += frameMs
        }
        points.append(to)
        return points
    }
}

/// One ring growing from 1.0 to 1.6 over 180 ms when the cursor arrives.
public struct LiveArrivalPulse: Equatable, Sendable {
    public var durationMs = 180
    public var fromScale = 1.0
    public var toScale = 1.6
    public init() {}

    public func scale(atMs milliseconds: Double) -> Double {
        let progress = min(max(milliseconds / Double(durationMs), 0), 1)
        return fromScale + (toScale - fromScale) * progress
    }
}

public enum LiveClickKind: String, Sendable { case single, double, right }

/// A click ripple: a dot at 30% of 28 pt growing to 28 pt over 160 ms.
public struct LiveRipple: Equatable, Sendable {
    public var startMs: Int
    public var durationMs = 160
    public var startFraction = 0.3
    public var endDiameter = 28.0

    public init(startMs: Int) { self.startMs = startMs }

    public func diameter(atMs milliseconds: Double) -> Double {
        let progress = min(max((milliseconds - Double(startMs)) / Double(durationMs), 0), 1)
        let start = endDiameter * startFraction
        return start + (endDiameter - start) * progress
    }

    /// A double click shows two ripples 70 ms apart.
    public static func ripples(for kind: LiveClickKind) -> [LiveRipple] {
        kind == .double ? [LiveRipple(startMs: 0), LiveRipple(startMs: 70)] : [LiveRipple(startMs: 0)]
    }

    /// A right click adds a square corner tick.
    public static func showsCornerTick(for kind: LiveClickKind) -> Bool { kind == .right }
}

public struct LiveDragTrail: Equatable, Sendable {
    public var from: CGPoint
    public var to: CGPoint
    public var width = 2.0
    public var fadeAfterDropMs = 200
    /// The hollow square at the source.
    public var sourceSquare = true
}

public enum LiveScrollDirection: String, Sendable { case up, down }

public struct LiveScrollChevrons: Equatable, Sendable {
    public var count = 2
    public var direction: LiveScrollDirection
}

/// What the executor just did, as the cursor needs to show it.
public enum LiveCursorCue: Equatable, Sendable {
    case glide(to: CGPoint)
    case click(at: CGPoint, kind: LiveClickKind)
    case typing(caret: CGRect?, secure: Bool)
    /// The executor's convention: a positive `dy` scrolls down.
    case scroll(dy: Int)
    case drag(from: CGPoint, to: CGPoint)
}

public struct LiveCursorPlan: Equatable, Sendable {
    public var glide: LiveGlide
    public var ripples: [LiveRipple] = []
    public var showsCornerTick = false
    public var arrivalPulse: LiveArrivalPulse?
    /// Reduce Motion shows a still ring for 400 ms instead of the pulse and ripples.
    public var staticRing = false
    public var caret: CGRect?
    public var lockGlyph = false
    public var dragTrail: LiveDragTrail?
    public var scrollChevrons: LiveScrollChevrons?
}

public enum LiveCursorPlanner {
    public static let caretWidth = 2.0

    public static func plan(cue: LiveCursorCue, from position: CGPoint, speed: LiveCursorSpeed, reduceMotion: Bool) -> LiveCursorPlan {
        let target: CGPoint
        switch cue {
        case .glide(let point): target = point
        case .click(let point, _): target = point
        case .typing(let caret, _): target = caret.map { CGPoint(x: $0.midX, y: $0.midY) } ?? position
        case .scroll: target = position
        case .drag(_, let destination): target = destination
        }
        let glide = LiveGlide.plan(from: position, to: target, speed: speed, reduceMotion: reduceMotion)
        var plan = LiveCursorPlan(glide: glide)
        plan.staticRing = reduceMotion
        plan.arrivalPulse = reduceMotion ? nil : LiveArrivalPulse()

        switch cue {
        case .glide:
            break
        case .click(_, let kind):
            if !reduceMotion {
                plan.ripples = LiveRipple.ripples(for: kind)
                plan.showsCornerTick = LiveRipple.showsCornerTick(for: kind)
            }
        case .typing(let caret, let secure):
            if secure {
                plan.lockGlyph = true
            } else if let caret {
                plan.caret = CGRect(x: caret.minX, y: caret.minY, width: caretWidth, height: caret.height)
            }
        case .scroll(let dy):
            plan.scrollChevrons = LiveScrollChevrons(direction: dy >= 0 ? .down : .up)
        case .drag(let source, let destination):
            plan.dragTrail = LiveDragTrail(from: source, to: destination)
        }
        return plan
    }
}

/// What the cursor does when its target is on another display.
public enum LiveDisplayCrossing: Equatable, Sendable {
    case sameDisplay
    /// The displays share an edge: the cursor travels through this point on it.
    case crossAtSharedEdge(CGPoint)
    /// The displays do not touch: fade out on one, fade in on the other.
    case fadeBetween(outMs: Int, inMs: Int)

    public static func plan(from start: CGPoint, to end: CGPoint, displays: [CGRect]) -> LiveDisplayCrossing {
        guard let source = displays.first(where: { $0.contains(start) }),
              let destination = displays.first(where: { $0.contains(end) }), source != destination else { return .sameDisplay }
        let slack = 1.0
        let dx = end.x - start.x
        let dy = end.y - start.y
        // Side by side: the shared edge is vertical.
        if abs(source.maxX - destination.minX) <= slack || abs(destination.maxX - source.minX) <= slack {
            let overlapMinY = max(source.minY, destination.minY)
            let overlapMaxY = min(source.maxY, destination.maxY)
            if overlapMaxY - overlapMinY > 0 {
                let edgeX = abs(source.maxX - destination.minX) <= slack ? source.maxX : source.minX
                let along = dx == 0 ? 0.5 : min(max((edgeX - start.x) / dx, 0), 1)
                let y = min(max(start.y + along * dy, overlapMinY), overlapMaxY)
                return .crossAtSharedEdge(CGPoint(x: edgeX, y: y))
            }
        }
        // Stacked: the shared edge is horizontal.
        if abs(source.maxY - destination.minY) <= slack || abs(destination.maxY - source.minY) <= slack {
            let overlapMinX = max(source.minX, destination.minX)
            let overlapMaxX = min(source.maxX, destination.maxX)
            if overlapMaxX - overlapMinX > 0 {
                let edgeY = abs(source.maxY - destination.minY) <= slack ? source.maxY : source.minY
                let along = dy == 0 ? 0.5 : min(max((edgeY - start.y) / dy, 0), 1)
                let x = min(max(start.x + along * dx, overlapMinX), overlapMaxX)
                return .crossAtSharedEdge(CGPoint(x: x, y: edgeY))
            }
        }
        return .fadeBetween(outMs: 80, inMs: 80)
    }
}
