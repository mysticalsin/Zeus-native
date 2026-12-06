import CoreGraphics
import Foundation

/// L4 / O8 / O9: guided targets, AX snap, and click gating for walkthroughs.
public enum GuidedPresent {
    public struct ResolvedTarget: Equatable, Sendable {
        public var screenPoint: CGPoint
        public var label: String
        public var waitForClick: Bool
        public var hitRect: CGRect?
        /// 1-based screenshot this step stays on.
        public var displayID: Int
        /// That display's frame in AppKit points. The ring and its accessibility step are drawn only here.
        public var displayFrame: CGRect

        public init(screenPoint: CGPoint, label: String, waitForClick: Bool, hitRect: CGRect? = nil,
                    displayID: Int, displayFrame: CGRect) {
            self.screenPoint = screenPoint
            self.label = label
            self.waitForClick = waitForClick
            self.hitRect = hitRect
            self.displayID = displayID
            self.displayFrame = displayFrame
        }
    }

    public static func resolve(
        step: Walkthrough.Step,
        shots: [ScreenShot],
        snapshot: AXSnapshot?
    ) -> ResolvedTarget? {
        let frames = displayFrames(from: shots)
        if step.screen != nil, WalkthroughStepDisplay.named(step.screen, displayCount: shots.count) == nil {
            return nil
        }
        let named = WalkthroughStepDisplay.named(step.screen, displayCount: shots.count)
        let mapper = PresentPointMapping.mapper(from: shots)
        let wait = step.waitForClick
        if let label = step.targetLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
           let snapshot,
           let placed = accessibilityTarget(label: label, snapshot: snapshot, mapper: mapper, frames: frames,
                                            named: named, shots: shots, wait: wait) {
            return placed
        }
        guard let target = step.target,
              let point = PresentPointMapping.screenPoint(x: target.x, y: target.y, screen: target.screen ?? step.screen, in: shots) else {
            return nil
        }
        guard let shotIndex = PresentScreenIndex.offset(screen: target.screen ?? step.screen, count: shots.count) else { return nil }
        let shot = shots[shotIndex]
        guard let placed = place(point: point, label: target.label ?? step.targetLabel ?? step.say, wait: wait,
                                 hitRect: nil, frames: frames, named: named, shot: shot, displayID: shotIndex + 1) else {
            return nil
        }
        let tol = PresentPointMapping.ringTolerancePoints(for: shot)
        let rect = CGRect(x: point.x - tol, y: point.y - tol, width: tol * 2, height: tol * 2)
        return ResolvedTarget(screenPoint: placed.screenPoint, label: placed.label, waitForClick: wait,
                              hitRect: rect, displayID: placed.displayID, displayFrame: placed.displayFrame)
    }

    /// A click on another display is not this step, even when the rectangle would contain it.
    public static func clickHits(_ click: CGPoint, target: ResolvedTarget, displays: [WalkthroughStepDisplay.Frame]) -> Bool {
        guard WalkthroughStepDisplay.owner(x: Double(click.x), y: Double(click.y), among: displays) == target.displayID else { return false }
        if let rect = target.hitRect { return HitRect.contains(click, in: rect) }
        return hypot(click.x - target.screenPoint.x, click.y - target.screenPoint.y) <= 60
    }

    public static func displayFrames(from shots: [ScreenShot]) -> [WalkthroughStepDisplay.Frame] {
        shots.enumerated().map { index, shot in
            WalkthroughStepDisplay.Frame(id: index + 1,
                                         minX: Double(shot.displayFrame.minX), minY: Double(shot.displayFrame.minY),
                                         maxX: Double(shot.displayFrame.maxX), maxY: Double(shot.displayFrame.maxY))
        }
    }

    private static func accessibilityTarget(
        label: String, snapshot: AXSnapshot, mapper: ScreenCoordinateMapper, frames: [WalkthroughStepDisplay.Frame],
        named: Int?, shots: [ScreenShot], wait: Bool
    ) -> ResolvedTarget? {
        let exact = snapshot.elements.filter { $0.label?.caseInsensitiveCompare(label) == .orderedSame }
        let fuzzy = snapshot.elements.filter { element in
            guard let text = element.label, !text.isEmpty else { return false }
            return text.caseInsensitiveCompare(label) != .orderedSame && text.localizedCaseInsensitiveContains(label)
        }
        for element in exact + fuzzy {
            guard let center = PresentPointMapping.screenCenter(of: element, mapper: mapper),
                  let id = WalkthroughStepDisplay.owner(x: Double(center.x), y: Double(center.y), among: frames),
                  named == nil || id == named,
                  shots.indices.contains(id - 1) else { continue }
            let rect = axHitRect(element: element, mapper: mapper)
            return ResolvedTarget(screenPoint: center, label: label, waitForClick: wait, hitRect: rect,
                                  displayID: id, displayFrame: shots[id - 1].displayFrame)
        }
        return nil
    }

    private static func place(
        point: CGPoint, label: String, wait: Bool, hitRect: CGRect?, frames: [WalkthroughStepDisplay.Frame],
        named: Int?, shot: ScreenShot, displayID: Int
    ) -> ResolvedTarget? {
        guard let owner = WalkthroughStepDisplay.owner(x: Double(point.x), y: Double(point.y), among: frames), owner == displayID else { return nil }
        if let named, owner != named { return nil }
        return ResolvedTarget(screenPoint: point, label: label, waitForClick: wait, hitRect: hitRect,
                              displayID: displayID, displayFrame: shot.displayFrame)
    }

    private static func axHitRect(element: AXSnapshotElement, mapper: ScreenCoordinateMapper) -> CGRect? {
        let frame = element.frame
        let corners = [
            CGPoint(x: frame.minX, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.maxY),
            CGPoint(x: frame.minX, y: frame.maxY),
        ]
        let mapped = corners.compactMap { mapper.convert($0, from: .ax, to: .screen, context: MapContext()) }
        guard mapped.count == 4 else { return nil }
        var rect = CGRect(origin: mapped[0], size: .zero)
        for p in mapped.dropFirst() { rect = rect.union(CGRect(origin: p, size: .zero)) }
        return rect.insetBy(dx: -4, dy: -4)
    }
}
