import Foundation

/// Color Lock tokens, easing curves, analytical damped harmonic springs, and 2D callout layout solver
/// adapted from Aaryan1524/Visualize (MIT License).
public struct VisualizeRGB: Codable, Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = min(1, max(0, r.isFinite ? r : 0))
        self.g = min(1, max(0, g.isFinite ? g : 0))
        self.b = min(1, max(0, b.isFinite ? b : 0))
    }

    public init(hex: UInt32) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
    }

    public func mixed(with other: VisualizeRGB, t: Double) -> VisualizeRGB {
        let u = min(1, max(0, t.isFinite ? t : 0))
        return VisualizeRGB(
            r: r + (other.r - r) * u,
            g: g + (other.g - g) * u,
            b: b + (other.b - b) * u
        )
    }
}

/// Structural monochrome palette + 5 saturated accent tokens for active focus and invisible forces.
public enum VisualizeTone: String, Codable, Equatable, Sendable, CaseIterable {
    case clayLight
    case clayMid
    case clayDark
    case graphite
    case orange
    case cobalt
    case ember
    case teal
    case gold

    public var isAccent: Bool {
        switch self {
        case .clayLight, .clayMid, .clayDark, .graphite: false
        case .orange, .cobalt, .ember, .teal, .gold: true
        }
    }

    public var rgb: VisualizeRGB {
        switch self {
        case .clayLight: VisualizeRGB(hex: 0xF1F0EA)
        case .clayMid: VisualizeRGB(hex: 0xD6D4CC)
        case .clayDark: VisualizeRGB(hex: 0x9B9991)
        case .graphite: VisualizeRGB(hex: 0x4B4E54)
        case .orange: VisualizeRGB(hex: 0xE05A1E)
        case .cobalt: VisualizeRGB(hex: 0x2563EB)
        case .ember: VisualizeRGB(hex: 0xEF4444)
        case .teal: VisualizeRGB(hex: 0x0D9488)
        case .gold: VisualizeRGB(hex: 0xD69624)
        }
    }

    /// Parses canonical names and common LLM synonyms cleanly.
    public static func parse(_ raw: String?, default fallback: VisualizeTone = .clayLight) -> VisualizeTone {
        guard let raw else { return fallback }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "claylight", "clay_light", "light", "white", "ivory", "silver": return .clayLight
        case "claymid", "clay_mid", "mid", "clay", "gray", "grey", "aluminum", "steel": return .clayMid
        case "claydark", "clay_dark", "dark", "charcoal", "slate": return .clayDark
        case "graphite", "black", "carbon", "iron", "titanium", "metal": return .graphite
        case "orange", "amber", "drive", "energy", "primary": return .orange
        case "cobalt", "blue", "cyan", "air", "cool", "cold", "water", "read": return .cobalt
        case "ember", "red", "crimson", "fire", "flame", "hot", "heat", "exhaust", "evict": return .ember
        case "teal", "green", "emerald", "mint", "thrust", "mist", "verified", "nitrogen": return .teal
        case "gold", "yellow", "brass", "copper", "torque", "charge": return .gold
        default: return fallback
        }
    }
}

public enum VisualizeTheme: String, Codable, Equatable, Sendable {
    case light
    case dark

    public var backdrop: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0xF6F5F0)
        case .dark: VisualizeRGB(hex: 0x111317)
        }
    }

    public var surfaceTile: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0xF1F0EA)
        case .dark: VisualizeRGB(hex: 0xECEAE2)
        }
    }

    public var dimmedSolidTarget: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0xE6E4DC)
        case .dark: VisualizeRGB(hex: 0x6B6F78)
        }
    }

    public var inkPrimary: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0x1B1B19)
        case .dark: VisualizeRGB(hex: 0xF3F2EC)
        }
    }

    public var inkSecondary: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0x5C5B55)
        case .dark: VisualizeRGB(hex: 0xA4A8B2)
        }
    }

    public var contourEdge: VisualizeRGB {
        switch self {
        case .light: VisualizeRGB(hex: 0x2D3036)
        case .dark: VisualizeRGB(hex: 0xD8DCE4)
        }
    }
}

/// Pure easing, 3-phase choreography, and analytical damped harmonic spring solvers.
public enum VisualizeMotionMath {
    public static func clamp01(_ x: Double) -> Double {
        guard x.isFinite else { return 0 }
        return min(1, max(0, x))
    }

    public static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        guard a.isFinite, b.isFinite, t.isFinite else { return a.isFinite ? a : 0 }
        return a + (b - a) * t
    }

    public static func easeInOut(_ t: Double) -> Double {
        let u = clamp01(t)
        return u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
    }

    public static func easeOut(_ t: Double) -> Double {
        let u = clamp01(t)
        return 1 - pow(1 - u, 3)
    }

    public static func easeIn(_ t: Double) -> Double {
        let u = clamp01(t)
        return u * u * u
    }

    /// Smooth bump: 0 at x=0, 1 at x=0.5, 0 at x=1.
    public static func bump(_ t: Double) -> Double {
        sin(.pi * clamp01(t))
    }

    /// Exponential frame smoothing rate matching Visualize Engine A (`1 - exp(-dt * speed)`).
    public static func expSmoothFactor(dt: Double, speed: Double) -> Double {
        guard dt.isFinite, speed.isFinite, dt > 0, speed > 0 else { return 0 }
        return 1.0 - exp(-dt * speed)
    }

    /// Maps global beat progress [0, 1] into a sub-window [start, end].
    public static func localPhase(_ progress: Double, start: Double, end: Double) -> Double {
        guard end > start else { return progress >= end ? 1 : 0 }
        return clamp01((progress - start) / (end - start))
    }

    public struct SpringState: Equatable, Sendable {
        public var value: Double
        public var velocity: Double

        public init(value: Double, velocity: Double = 0) {
            self.value = value.isFinite ? value : 0
            self.velocity = velocity.isFinite ? velocity : 0
        }
    }

    /// Exact closed-form analytical damped harmonic spring (critically, under-, and over-damped).
    /// Unconditionally stable for any non-negative `dt`.
    public static func stepSpring(
        _ state: SpringState,
        target: Double,
        dt: Double,
        stiffness: Double = 180,
        dampingRatio: Double = 0.86
    ) -> SpringState {
        let safeTarget = target.isFinite ? target : state.value
        guard dt.isFinite, dt > 0, stiffness.isFinite, stiffness > 0 else {
            return state
        }
        let clampedDT = min(dt, 0.25)
        let omega = sqrt(stiffness)
        let zeta = max(0.05, dampingRatio.isFinite ? dampingRatio : 1.0)
        let x0 = state.value - safeTarget
        let v0 = state.velocity

        if abs(x0) < 1e-5 && abs(v0) < 1e-5 {
            return SpringState(value: safeTarget, velocity: 0)
        }

        let xNew: Double
        let vNew: Double
        if abs(zeta - 1.0) < 1e-4 {
            // Critically damped
            let decay = exp(-omega * clampedDT)
            let c1 = x0
            let c2 = v0 + omega * x0
            xNew = (c1 + c2 * clampedDT) * decay
            vNew = (c2 - omega * (c1 + c2 * clampedDT)) * decay
        } else if zeta < 1.0 {
            // Underdamped
            let omegaD = omega * sqrt(1.0 - zeta * zeta)
            let decay = exp(-zeta * omega * clampedDT)
            let c1 = x0
            let c2 = (v0 + zeta * omega * x0) / omegaD
            let cosT = cos(omegaD * clampedDT)
            let sinT = sin(omegaD * clampedDT)
            xNew = decay * (c1 * cosT + c2 * sinT)
            vNew = decay * (
                (-zeta * omega * c1 + omegaD * c2) * cosT
                + (-zeta * omega * c2 - omegaD * c1) * sinT
            )
        } else {
            // Overdamped
            let s = omega * sqrt(zeta * zeta - 1.0)
            let r1 = -omega * zeta + s
            let r2 = -omega * zeta - s
            let c1 = (v0 - r2 * x0) / (r1 - r2)
            let c2 = x0 - c1
            let e1 = exp(r1 * clampedDT)
            let e2 = exp(r2 * clampedDT)
            xNew = c1 * e1 + c2 * e2
            vNew = c1 * r1 * e1 + c2 * r2 * e2
        }

        let nextVal = safeTarget + xNew
        guard nextVal.isFinite, vNew.isFinite else {
            return SpringState(value: safeTarget, velocity: 0)
        }
        return SpringState(value: nextVal, velocity: vNew)
    }

    /// Parabolic/sinusoidal lift-arc offset for Engine C track promotion (`-peakHeight * sin(pi * u)`).
    public static func liftArcOffset(progress: Double, peakHeight: Double = 36) -> Double {
        let u = clamp01(progress)
        guard peakHeight.isFinite else { return 0 }
        return -peakHeight * sin(.pi * u)
    }
}

/// 2D point and rectangle types (Foundation-only for Linux portability).
public struct VisualizePoint2D: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
    }
}

public struct VisualizeRect2D: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
        self.width = max(0, width.isFinite ? width : 0)
        self.height = max(0, height.isFinite ? height : 0)
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width * 0.5 }
    public var midY: Double { y + height * 0.5 }

    public func intersects(_ other: VisualizeRect2D, padding: Double = 0) -> Bool {
        minX - padding < other.maxX && maxX + padding > other.minX
            && minY - padding < other.maxY && maxY + padding > other.minY
    }
}

/// 6-iteration 2D AABB repulsion solver for floating callout badges (capped at <= 2 in Engine A, <= 1 in Engine C).
public enum VisualizeCalloutSolver {
    public struct Input: Equatable, Sendable {
        public let id: String
        public let label: String
        public let anchor: VisualizePoint2D
        public let accent: VisualizeTone

        public init(id: String, label: String, anchor: VisualizePoint2D, accent: VisualizeTone = .orange) {
            self.id = id
            self.label = label
            self.anchor = anchor
            self.accent = accent
        }
    }

    public struct Placed: Equatable, Sendable {
        public let id: String
        public let label: String
        public let anchor: VisualizePoint2D
        public let box: VisualizeRect2D
        public let elbow: VisualizePoint2D
        public let accent: VisualizeTone
    }

    public static func resolve(
        _ inputs: [Input],
        viewportWidth: Double,
        viewportHeight: Double,
        engine: VisualizeEngineKind
    ) -> [Placed] {
        let cap = engine == .engineC ? 1 : 2
        let w = max(320, viewportWidth.isFinite ? viewportWidth : 960)
        let h = max(240, viewportHeight.isFinite ? viewportHeight : 640)
        let safeMinX = 20.0
        let safeMaxX = w - 20.0
        let safeMinY = 64.0
        // Keep clear of floating subtitle bar + bottom pill dock.
        let safeMaxY = max(safeMinY + 60, h - 136.0)

        struct Working {
            let input: Input
            var box: VisualizeRect2D
        }

        var working: [Working] = inputs.prefix(cap).enumerated().map { idx, item in
            let charWidth = 7.4
            let boxW = min(230.0, max(84.0, Double(item.label.count) * charWidth + 24.0))
            let boxH = 30.0
            let preferLeft = item.anchor.x > w * 0.54
            let rawX = preferLeft ? (item.anchor.x - boxW - 34.0) : (item.anchor.x + 34.0)
            let rawY = item.anchor.y - boxH * 0.5 + (idx == 0 ? -24.0 : 28.0)
            let clampedX = min(max(rawX, safeMinX), max(safeMinX, safeMaxX - boxW))
            let clampedY = min(max(rawY, safeMinY), max(safeMinY, safeMaxY - boxH))
            return Working(
                input: item,
                box: VisualizeRect2D(x: clampedX, y: clampedY, width: boxW, height: boxH)
            )
        }

        // 6-iteration AABB repulsion pass.
        let pad = 10.0
        if working.count > 1 {
            for _ in 0..<6 {
                for i in 0..<working.count {
                    for j in (i + 1)..<working.count {
                        let a = working[i].box
                        let b = working[j].box
                        if a.intersects(b, padding: pad) {
                            let overlapY = min(a.maxY + pad - b.minY, b.maxY + pad - a.minY)
                            let push = max(6.0, overlapY * 0.55)
                            if a.midY <= b.midY {
                                working[i].box.y = max(safeMinY, working[i].box.y - push)
                                working[j].box.y = min(safeMaxY - working[j].box.height, working[j].box.y + push)
                            } else {
                                working[i].box.y = min(safeMaxY - working[i].box.height, working[i].box.y + push)
                                working[j].box.y = max(safeMinY, working[j].box.y - push)
                            }
                        }
                    }
                }
            }
        }

        return working.map { item in
            let box = item.box
            let attachRight = item.input.anchor.x >= box.midX
            let edgeX = attachRight ? box.maxX : box.minX
            let elbow = VisualizePoint2D(
                x: edgeX + (attachRight ? 12.0 : -12.0),
                y: box.midY
            )
            return Placed(
                id: item.input.id,
                label: item.input.label,
                anchor: item.input.anchor,
                box: box,
                elbow: elbow,
                accent: item.input.accent
            )
        }
    }
}
