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
        public var role: String?
        public var windowID: String?
        public var captureRevision: Int?

        public init(screenPoint: CGPoint, label: String, waitForClick: Bool, hitRect: CGRect? = nil,
                    displayID: Int? = nil, displayFrame: CGRect? = nil, role: String? = nil,
                    windowID: String? = nil, captureRevision: Int? = nil) {
            self.screenPoint = screenPoint
            self.label = label
            self.waitForClick = waitForClick
            self.hitRect = hitRect
            self.displayID = displayID
            self.displayFrame = displayFrame
            self.role = role
            self.windowID = windowID
            self.captureRevision = captureRevision
        }
    }

    public static func resolve(
        step: Walkthrough.Step,
        shots: [ScreenShot],
        snapshot: AXSnapshot?,
        fallbackDisplays: [DisplayMap] = []
    ) -> ResolvedTarget? {
        let displays = shots.isEmpty ? fallbackDisplays : PresentPointMapping.displays(from: shots)
        let mapper = ScreenCoordinateMapper(displays: displays)
        let wait = step.waitForClick
        let named = step.screen ?? step.target?.screen
        if let named, PresentScreenIndex.offset(screen: named, count: displays.count) == nil {
            return nil
        }
        if let label = step.targetLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
           let snapshot,
           let resolved = accessibilityTarget(label: label, snapshot: snapshot, mapper: mapper, displays: displays,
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
            label: step.target?.label ?? step.targetLabel ?? step.say,
            waitForClick: wait,
            hitRect: rect,
            displayID: shotIndex + 1,
            displayFrame: shot.displayFrame
        )
    }

    public static func clickHits(_ click: CGPoint, target: ResolvedTarget) -> Bool {
        if let frame = target.displayFrame {
            let display = WalkthroughDisplay(
                id: target.displayID ?? 0,
                minX: Double(frame.minX), minY: Double(frame.minY),
                width: Double(frame.width), height: Double(frame.height))
            guard WalkthroughDisplayAdvance.contains(x: Double(click.x), y: Double(click.y), display: display) else { return false }
        }
        if let rect = target.hitRect { return HitRect.contains(click, in: rect) }
        return hypot(click.x - target.screenPoint.x, click.y - target.screenPoint.y) <= 60
    }

    /// A click on another display is not this step, even when the rectangle would contain it.
    public static func clickHits(_ click: CGPoint, target: ResolvedTarget, displays: [WalkthroughStepDisplay.Frame]) -> Bool {
        if let targetDisplay = target.displayID {
            guard WalkthroughStepDisplay.owner(x: Double(click.x), y: Double(click.y), among: displays) == targetDisplay else {
                return false
            }
        }
        return clickHits(click, target: target)
    }

    public static func displayFrames(from shots: [ScreenShot]) -> [WalkthroughStepDisplay.Frame] {
        shots.enumerated().map { index, shot in
            WalkthroughStepDisplay.Frame(id: index + 1,
                                         minX: Double(shot.displayFrame.minX), minY: Double(shot.displayFrame.minY),
                                         maxX: Double(shot.displayFrame.maxX), maxY: Double(shot.displayFrame.maxY))
        }
    }

    public static func displayFrames(from displays: [DisplayMap]) -> [WalkthroughStepDisplay.Frame] {
        displays.map { display in
            WalkthroughStepDisplay.Frame(id: display.id,
                                         minX: Double(display.frame.minX), minY: Double(display.frame.minY),
                                         maxX: Double(display.frame.maxX), maxY: Double(display.frame.maxY))
        }
    }

    private static func accessibilityTarget(
        label: String,
        snapshot: AXSnapshot,
        mapper: ScreenCoordinateMapper,
        displays: [DisplayMap],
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
            guard element.enabled, !element.isSecure else { continue }
            guard let elementLabel = element.label?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !elementLabel.isEmpty, !elementLabel.contains("\n") else { continue }
            let exact = elementLabel.caseInsensitiveCompare(label) == .orderedSame
            let partial = !exact && elementLabel.localizedCaseInsensitiveContains(label)
            guard exact || partial else { continue }
            guard let center = PresentPointMapping.screenCenter(of: element, mapper: mapper),
                  let display = mapper.display(containing: center) else { continue }
            located.append(Located(element: element, center: center, displayID: display.id, exact: exact))
        }
        let matches = located.map { WalkthroughLabelMatch(displayID: $0.displayID, exact: $0.exact) }
        guard let index = WalkthroughDisplayAdvance.chosenIndex(matches, namedDisplay: named) else { return nil }
        let pick = located[index]
        guard let frame = displays.first(where: { $0.id == pick.displayID })?.frame,
              let elementLabel = pick.element.label?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return ResolvedTarget(
            screenPoint: pick.center,
            label: elementLabel,
            waitForClick: wait,
            hitRect: axHitRect(element: pick.element, mapper: mapper),
            displayID: pick.displayID,
            displayFrame: frame,
            role: pick.element.role,
            windowID: snapshot.window ?? "",
            captureRevision: snapshot.id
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
