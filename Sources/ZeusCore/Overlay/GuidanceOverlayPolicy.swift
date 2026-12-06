import CoreGraphics
import Foundation

/// sRGB components in 0...1. The composer outline uses `composerRed` (#E34242).
public struct GuidanceColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init?(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        guard [red, green, blue, alpha].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return nil }
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// #E34242. White text on this fill is below the 4.5:1 text threshold, so pills use a light fill.
    public static let composerRed = GuidanceColor(red: 227.0 / 255.0, green: 66.0 / 255.0, blue: 66.0 / 255.0, alpha: 1)!

    /// `#RRGGBB` for the scene mark. Alpha stays on the color and is not part of this string.
    public var hexRGB: String {
        func byte(_ channel: Double) -> Int { Int((min(max(channel, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }
}

public enum GuidanceMarkScope: String, Sendable, Equatable {
    /// Cleared when the turn, the session, or Escape-equivalent dismissal ends.
    case turn
    /// Kept when turn marks clear. Removed only by an explicit user clear or app exit.
    case user
}

public enum GuidanceMarkKind: String, Sendable, Equatable {
    /// Rounded frame. The local name for the spec's frame kind. This slice draws it directly.
    case roundedFrame
    /// Instruction pill. The local name for the spec's pill kind.
    case pill
}

/// One window a capture might photograph.
public struct GuidanceCaptureWindow: Equatable, Sendable {
    public var windowID: Int
    public var title: String
    /// True for a guidance overlay panel. Those windows are transparent marks and must not be captured.
    public var isGuidanceOverlay: Bool

    public init(windowID: Int, title: String, isGuidanceOverlay: Bool) {
        self.windowID = windowID
        self.title = title
        self.isGuidanceOverlay = isGuidanceOverlay
    }
}

/// Capture keeps the composer and every other window. It drops guidance overlay windows so a
/// transparent mark cannot be photographed back into the next frame.
public enum GuidanceCaptureFilter {
    public static func included(_ windows: [GuidanceCaptureWindow]) -> [GuidanceCaptureWindow] {
        windows.filter { !$0.isGuidanceOverlay }
    }

    public static func excludedIDs(_ windows: [GuidanceCaptureWindow]) -> Set<Int> {
        Set(windows.filter(\.isGuidanceOverlay).map(\.windowID))
    }

    public static func excludedIDs(registered overlayIDs: Set<Int>, candidates: Set<Int>) -> Set<Int> {
        overlayIDs.intersection(candidates)
    }

    /// Windows a caller may put back into a capture that excludes this app.
    /// Guidance overlay windows are never put back, so the transparent marks cannot re-enter the image.
    public static func exceptedContentWindows(candidates: [Int], overlayIDs: Set<Int>) -> [Int] {
        var seen = Set<Int>()
        return candidates.filter { candidate in
            guard !overlayIDs.contains(candidate), seen.insert(candidate).inserted else { return false }
            return true
        }
    }
}

public enum GuidancePointerMode: String, Sendable, Equatable {
    /// The full-screen panel ignores the pointer. Underlying controls receive clicks and keys.
    case passive
    /// Only `hitTargets` take the pointer, each on its own small panel. The rest of the display does not.
    case boundedHits
}

public enum GuidanceSpaceBehavior: String, Sendable, Equatable {
    /// The panel follows the active Space, matching the chat window.
    case activeSpace
    /// The panel joins every Space. Desktop guidance for another app uses this.
    /// Full-screen and protected-content behavior is platform-limited and is not claimed here.
    case allSpaces
}

/// The Space flags a guidance panel applies. Active Space and every Space are not combined.
public struct GuidanceWindowChrome: Equatable, Sendable {
    public var joinsEverySpace: Bool
    public var movesToActiveSpace: Bool
    public var fullScreenAuxiliary: Bool
    public var ignoresCycle: Bool
    public var stationary: Bool

    /// True when the panel does exactly one of "follow the active Space" or "stay on every Space".
    public var isConsistent: Bool {
        joinsEverySpace != movesToActiveSpace && stationary == joinsEverySpace
            && fullScreenAuxiliary && ignoresCycle
    }
}

public enum GuidanceHitRole: String, Sendable, Equatable {
    case close
    case approve
    case dismiss
}

public struct GuidanceHitTarget: Equatable, Sendable, Identifiable {
    public var id: String
    public var displayID: Int
    public var overlayRect: CGRect
    public var accessibilityLabel: String
    public var role: GuidanceHitRole

    public init(id: String, displayID: Int, overlayRect: CGRect, accessibilityLabel: String, role: GuidanceHitRole) {
        self.id = id
        self.displayID = displayID
        self.overlayRect = overlayRect
        self.accessibilityLabel = accessibilityLabel
        self.role = role
    }
}

/// How an overlay window treats the pointer, the keyboard, and Spaces.
///
/// Passive mode sets `ignoresMouseEvents`. Bounded hits do not flip that flag on the
/// full-screen panel. Each hit is a separate non-activating panel sized to its rect,
/// so a click outside those rects is never delivered to Zeus.
public struct GuidanceOverlayPolicy: Equatable, Sendable {
    public var mode: GuidancePointerMode
    public var spaceBehavior: GuidanceSpaceBehavior
    public var excludesFromCapture: Bool
    public var canBecomeKey: Bool
    public var canBecomeMain: Bool
    public var activatesApplication: Bool
    public var hitTargets: [GuidanceHitTarget]

    public init(mode: GuidancePointerMode, spaceBehavior: GuidanceSpaceBehavior, excludesFromCapture: Bool,
                canBecomeKey: Bool, canBecomeMain: Bool, activatesApplication: Bool, hitTargets: [GuidanceHitTarget]) {
        self.mode = mode
        self.spaceBehavior = spaceBehavior
        self.excludesFromCapture = excludesFromCapture
        self.canBecomeKey = canBecomeKey
        self.canBecomeMain = canBecomeMain
        self.activatesApplication = activatesApplication
        self.hitTargets = hitTargets
    }

    public static func passive(space: GuidanceSpaceBehavior = .activeSpace) -> GuidanceOverlayPolicy {
        GuidanceOverlayPolicy(mode: .passive, spaceBehavior: space, excludesFromCapture: true,
                              canBecomeKey: false, canBecomeMain: false, activatesApplication: false, hitTargets: [])
    }

    public static func bounded(hits: [GuidanceHitTarget], space: GuidanceSpaceBehavior = .activeSpace) -> GuidanceOverlayPolicy {
        GuidanceOverlayPolicy(mode: .boundedHits, spaceBehavior: space, excludesFromCapture: true,
                              canBecomeKey: false, canBecomeMain: false, activatesApplication: false, hitTargets: hits)
    }

    /// True when the full-screen surface must not receive the pointer.
    /// Bounded mode still returns true: the full-screen panel stays click-through,
    /// and only the small hit panels accept clicks.
    public var fullScreenIgnoresMouse: Bool { true }

    public var windowChrome: GuidanceWindowChrome {
        switch spaceBehavior {
        case .activeSpace:
            return GuidanceWindowChrome(joinsEverySpace: false, movesToActiveSpace: true,
                                        fullScreenAuxiliary: true, ignoresCycle: true, stationary: false)
        case .allSpaces:
            return GuidanceWindowChrome(joinsEverySpace: true, movesToActiveSpace: false,
                                        fullScreenAuxiliary: true, ignoresCycle: true, stationary: true)
        }
    }

    public func target(atOverlay point: CGPoint, displayID: Int) -> GuidanceHitTarget? {
        guard mode == .boundedHits, point.x.isFinite, point.y.isFinite, hitIdentifiersAreDistinct else { return nil }
        return hitTargets.first { $0.displayID == displayID && Self.contains($0.overlayRect, point) }
    }

    /// A hit only where the rect lies on that display. A point past the display's far edge is not a hit.
    public func target(atOverlay point: CGPoint, displayID: Int, layout: GuidanceDisplayLayout) -> GuidanceHitTarget? {
        guard mode == .boundedHits, point.x.isFinite, point.y.isFinite, layout.hasDistinctIDs, hitIdentifiersAreDistinct else { return nil }
        guard let display = layout.display(id: displayID) else { return nil }
        let bounds = CGRect(origin: .zero, size: display.frame.size)
        guard Self.contains(bounds, point) else { return nil }
        return hitTargets.first { target in
            guard target.displayID == displayID, let clamped = Self.clamped(target.overlayRect, to: bounds) else { return false }
            return Self.contains(clamped, point)
        }
    }

    /// Desktop frames for the small hit panels. Empty in passive mode.
    /// A rect that runs past its display is cut back to that display, so the panel does not cover the next one.
    public func hitPanelFrames(layout: GuidanceDisplayLayout) -> [CGRect] {
        hitPanels(layout: layout).map(\.desktopFrame)
    }

    public func hitPanels(layout: GuidanceDisplayLayout) -> [GuidanceHitPanel] {
        guard mode == .boundedHits, layout.hasDistinctIDs, hitIdentifiersAreDistinct else { return [] }
        return hitTargets.compactMap { target in
            guard let display = layout.display(id: target.displayID) else { return nil }
            let bounds = CGRect(origin: .zero, size: display.frame.size)
            guard let clamped = Self.clamped(target.overlayRect, to: bounds) else { return nil }
            guard let desktop = GuidanceCoordinates.convert(rect: clamped, from: .overlay, to: .desktop,
                                                            layout: layout, context: GuidanceMapContext(displayID: target.displayID)) else { return nil }
            let onDisplay = desktop.intersection(display.frame)
            guard GuidanceGeometry.rect(onDisplay) else { return nil }
            return GuidanceHitPanel(target: target, desktopFrame: onDisplay)
        }
    }

    private var hitIdentifiersAreDistinct: Bool {
        var seen = Set<String>()
        return hitTargets.allSatisfy { seen.insert($0.id).inserted }
    }

    /// Half-open. A point on the maximum edge belongs to the next region, not this one.
    private static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        rect.width > 0 && rect.height > 0 && point.x >= rect.minX && point.x < rect.maxX
            && point.y >= rect.minY && point.y < rect.maxY
    }

    private static func clamped(_ rect: CGRect, to bounds: CGRect) -> CGRect? {
        let hit = rect.intersection(bounds)
        guard GuidanceGeometry.rect(hit) else { return nil }
        return hit
    }
}

/// A bounded control after it has been cut back to its display.
public struct GuidanceHitPanel: Equatable, Sendable {
    public var target: GuidanceHitTarget
    /// Desktop points. This does not extend onto a neighboring display.
    public var desktopFrame: CGRect
}

public struct GuidanceFrameMark: Equatable, Sendable, Identifiable {
    public var id: String
    public var scope: GuidanceMarkScope
    public var displayID: Int
    public var overlayRect: CGRect
    public var cornerRadiusPt: Double
    public var strokeWidthPt: Double
    public var color: GuidanceColor
    public var accessibilityLabel: String

    public init(id: String, scope: GuidanceMarkScope, displayID: Int, overlayRect: CGRect,
                cornerRadiusPt: Double, strokeWidthPt: Double, color: GuidanceColor, accessibilityLabel: String) {
        self.id = id
        self.scope = scope
        self.displayID = displayID
        self.overlayRect = overlayRect
        self.cornerRadiusPt = cornerRadiusPt
        self.strokeWidthPt = strokeWidthPt
        self.color = color
        self.accessibilityLabel = accessibilityLabel
    }
}

public struct GuidancePillMark: Equatable, Sendable, Identifiable {
    public var id: String
    public var scope: GuidanceMarkScope
    public var displayID: Int
    public var overlayRect: CGRect
    public var text: String
    public var accessibilityLabel: String

    public init(id: String, scope: GuidanceMarkScope, displayID: Int, overlayRect: CGRect, text: String, accessibilityLabel: String) {
        self.id = id
        self.scope = scope
        self.displayID = displayID
        self.overlayRect = overlayRect
        self.text = text
        self.accessibilityLabel = accessibilityLabel
    }
}

/// Retained marks for this slice. Turn marks and user marks clear independently.
/// This is not the scene-protocol reducer. Frame and pill are the two kinds Fixture B draws.
public struct GuidanceMarkStore: Equatable, Sendable {
    public private(set) var frames: [GuidanceFrameMark]
    public private(set) var pills: [GuidancePillMark]

    public init(frames: [GuidanceFrameMark] = [], pills: [GuidancePillMark] = []) {
        self.frames = frames
        self.pills = pills
    }

    public mutating func upsert(_ frame: GuidanceFrameMark) {
        frames.removeAll { $0.id == frame.id }
        frames.append(frame)
    }

    public mutating func upsert(_ pill: GuidancePillMark) {
        pills.removeAll { $0.id == pill.id }
        pills.append(pill)
    }

    public mutating func clear(scope: GuidanceMarkScope) {
        frames.removeAll { $0.scope == scope }
        pills.removeAll { $0.scope == scope }
    }

    public mutating func clearAll() {
        frames.removeAll()
        pills.removeAll()
    }

    public func frames(on displayID: Int) -> [GuidanceFrameMark] {
        frames.filter { $0.displayID == displayID }
    }

    public func pills(on displayID: Int) -> [GuidancePillMark] {
        pills.filter { $0.displayID == displayID }
    }
}
