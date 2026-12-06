import CoreGraphics
import Foundation

/// L4 / O8 / O9: guided targets, AX snap, and click gating for walkthroughs.
public enum GuidedPresent {
    public struct ResolvedTarget: Equatable, Sendable {
        public var screenPoint: CGPoint
        public var label: String
        public var waitForClick: Bool
        public var hitRect: CGRect?
        /// 1-based display that owns this target. A click outside its frame does not advance.
        public var displayID: Int?
        public var displayFrame: CGRect?

        public init(screenPoint: CGPoint, label: String, waitForClick: Bool, hitRect: CGRect? = nil,
                    displayID: Int? = nil, displayFrame: CGRect? = nil) {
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
        let mapper = PresentPointMapping.mapper(from: shots)
        let wait = step.waitForClick
        let named = step.screen ?? step.target?.screen
        if let named, PresentScreenIndex.offset(screen: named, count: shots.count) == nil {
            return nil
        }
        if let label = step.targetLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
           let snapshot,
           let resolved = accessibilityTarget(label: label, snapshot: snapshot, mapper: mapper, shots: shots,
                                              named: named, wait: wait) {
            return resolved
        }
        guard let target = step.target else { return nil }
        let screen = named ?? target.screen
        guard let point = PresentPointMapping.screenPoint(x: target.x, y: target.y, screen: screen, in: shots),
              let shotIndex = PresentScreenIndex.offset(screen: screen, count: shots.count) else {
            return nil
        }
        let shot = shots[shotIndex]
        let tol = PresentPointMapping.ringTolerancePoints(for: shot)
        let rect = CGRect(x: point.x - tol, y: point.y - tol, width: tol * 2, height: tol * 2)
        return ResolvedTarget(
            screenPoint: point,
            label: step.target?.label ?? step.say,
            waitForClick: wait,
            hitRect: rect,
            displayID: shotIndex + 1,
            displayFrame: shot.displayFrame
        )
    }

    public static func clickHits(_ click: CGPoint, target: ResolvedTarget) -> Bool {
        if let frame = target.displayFrame, !frame.contains(click) { return false }
        if let rect = target.hitRect { return HitRect.contains(click, in: rect) }
        return hypot(click.x - target.screenPoint.x, click.y - target.screenPoint.y) <= 60
    }

    private static func accessibilityTarget(
        label: String,
        snapshot: AXSnapshot,
        mapper: ScreenCoordinateMapper,
        shots: [ScreenShot],
        named: Int?,
        wait: Bool
    ) -> ResolvedTarget? {
        struct Located {
            var element: AXSnapshotElement
            var center: CGPoint
            var displayID: Int
            var exact: Bool
        }
        var located: [Located] = []
        for element in snapshot.elements {
            let exact = element.label?.caseInsensitiveCompare(label) == .orderedSame
            let partial = !exact && (element.label ?? "").localizedCaseInsensitiveContains(label)
            guard exact || partial else { continue }
            guard let center = PresentPointMapping.screenCenter(of: element, mapper: mapper),
                  let display = mapper.display(containing: center) else { continue }
            located.append(Located(element: element, center: center, displayID: display.id, exact: exact))
        }
        let matches = located.map { WalkthroughLabelMatch(displayID: $0.displayID, exact: $0.exact) }
        guard let index = WalkthroughDisplayAdvance.chosenIndex(matches, namedDisplay: named) else { return nil }
        let pick = located[index]
        let frame = PresentPointMapping.displays(from: shots).first { $0.id == pick.displayID }?.frame
        return ResolvedTarget(
            screenPoint: pick.center,
            label: label,
            waitForClick: wait,
            hitRect: axHitRect(element: pick.element, mapper: mapper),
            displayID: pick.displayID,
            displayFrame: frame
        )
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
