import Foundation

/// Reference tools for the glass host. A sibling replaces any slot by registering the same id
/// before these fill the empty ones. They build host marks only. They do not speak the
/// explanation wire format; `WhiteboardSceneProjection` is the handoff for that wiring.
public enum WhiteboardHostTools {
    public static let slotOrder = ["select", "hand", "rectangle", "diamond", "ellipse", "arrow", "line", "ink", "text", "note", "eraser"]

    public static func referenceSlots() -> [WhiteboardToolSlot] {
        [
            inert(id: "select", title: "Select", capturesEmptyGlass: false),
            hand(),
            box(id: "rectangle", title: "Rect", kind: .rectangle),
            box(id: "diamond", title: "Diamond", kind: .diamond),
            box(id: "ellipse", title: "Ellipse", kind: .ellipse),
            segment(id: "arrow", title: "Arrow", kind: .arrow),
            segment(id: "line", title: "Line", kind: .line),
            ink(),
            text(),
            note(),
            eraser(),
        ]
    }

    public static func installReference(into registry: inout WhiteboardToolRegistry) {
        for slot in referenceSlots() {
            registry.register(slot, replace: false)
        }
    }

    private static func inert(id: String, title: String, capturesEmptyGlass: Bool) -> WhiteboardToolSlot {
        let empty: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { _ in WhiteboardToolEffect() }
        return WhiteboardToolSlot(id: id, title: title, capturesEmptyGlass: capturesEmptyGlass, begin: empty, move: empty, end: empty)
    }

    private static func hand() -> WhiteboardToolSlot {
        let move: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            guard let previous = context.points.dropLast().last else { return WhiteboardToolEffect() }
            return WhiteboardToolEffect(pan: WhiteboardPoint(x: previous.x - context.current.x, y: previous.y - context.current.y))
        }
        let empty: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { _ in WhiteboardToolEffect() }
        return WhiteboardToolSlot(id: "hand", title: "Hand", capturesEmptyGlass: true, begin: empty, move: move, end: empty)
    }

    private static func box(id: String, title: String, kind: WhiteboardMarkKind) -> WhiteboardToolSlot {
        let update: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            let framed = frame(context.start, context.current)
            guard framed.size.width >= 1, framed.size.height >= 1 else {
                return WhiteboardToolEffect(clearDraft: true)
            }
            return WhiteboardToolEffect(draft: shape(context, kind: kind, origin: framed.origin, size: framed.size, points: []))
        }
        let finish: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            let framed = frame(context.start, context.current)
            guard framed.size.width >= 4, framed.size.height >= 4 else { return WhiteboardToolEffect(clearDraft: true) }
            return WhiteboardToolEffect(commit: shape(context, kind: kind, origin: framed.origin, size: framed.size, points: []), clearDraft: true)
        }
        return WhiteboardToolSlot(id: id, title: title, capturesEmptyGlass: true, begin: update, move: update, end: finish)
    }

    private static func segment(id: String, title: String, kind: WhiteboardMarkKind) -> WhiteboardToolSlot {
        let update: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            guard whiteboardDistance(context.start, context.current) >= 1 else { return WhiteboardToolEffect(clearDraft: true) }
            return WhiteboardToolEffect(draft: shape(context, kind: kind, origin: context.start, size: .init(width: 0, height: 0), points: [context.start, context.current]))
        }
        let finish: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            guard whiteboardDistance(context.start, context.current) >= 4 else { return WhiteboardToolEffect(clearDraft: true) }
            return WhiteboardToolEffect(commit: shape(context, kind: kind, origin: context.start, size: .init(width: 0, height: 0), points: [context.start, context.current]), clearDraft: true)
        }
        return WhiteboardToolSlot(id: id, title: title, capturesEmptyGlass: true, begin: update, move: update, end: finish)
    }

    private static func ink() -> WhiteboardToolSlot {
        let update: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            guard context.points.count >= 2 else { return WhiteboardToolEffect() }
            return WhiteboardToolEffect(draft: shape(context, kind: .ink, origin: context.points[0], size: .init(width: 0, height: 0), points: context.points))
        }
        let finish: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            guard context.points.count >= 2 else { return WhiteboardToolEffect(clearDraft: true) }
            return WhiteboardToolEffect(commit: shape(context, kind: .ink, origin: context.points[0], size: .init(width: 0, height: 0), points: context.points), clearDraft: true)
        }
        return WhiteboardToolSlot(id: "ink", title: "Ink", capturesEmptyGlass: true, begin: update, move: update, end: finish)
    }

    private static func text() -> WhiteboardToolSlot {
        let empty: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { _ in WhiteboardToolEffect() }
        let finish: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            var mark = shape(context, kind: .label, origin: context.current, size: .init(width: 0, height: 0), points: [])
            mark.text = "Text"
            mark.accessibleDescription = "Text"
            return WhiteboardToolEffect(commit: mark, editTextID: mark.id)
        }
        return WhiteboardToolSlot(id: "text", title: "Text", capturesEmptyGlass: true, placesOnClick: true, begin: empty, move: empty, end: finish)
    }

    private static func note() -> WhiteboardToolSlot {
        let update: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            let framed = frame(context.start, context.current)
            let size = WhiteboardSize(width: max(160, framed.size.width), height: max(110, framed.size.height))
            var mark = shape(context, kind: .card, origin: framed.origin, size: size, points: [])
            mark.text = "Note"
            mark.style.fill = WhiteboardInkColor.ink.rawValue
            mark.style.fillOpacity = 0.22
            mark.accessibleDescription = "Note"
            return WhiteboardToolEffect(draft: mark)
        }
        let finish: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            let framed = frame(context.start, context.current)
            let size = WhiteboardSize(width: max(160, framed.size.width), height: max(110, framed.size.height))
            var mark = shape(context, kind: .card, origin: framed.origin, size: size, points: [])
            mark.text = "Note"
            mark.style.fill = WhiteboardInkColor.ink.rawValue
            mark.style.fillOpacity = 0.22
            mark.accessibleDescription = "Note"
            return WhiteboardToolEffect(commit: mark, clearDraft: true, editTextID: mark.id)
        }
        return WhiteboardToolSlot(id: "note", title: "Note", capturesEmptyGlass: true, begin: update, move: update, end: finish)
    }

    private static func eraser() -> WhiteboardToolSlot {
        let rub: @Sendable (WhiteboardToolContext) -> WhiteboardToolEffect = { context in
            WhiteboardToolEffect(removeIDs: context.hits)
        }
        return WhiteboardToolSlot(id: "eraser", title: "Eraser", capturesEmptyGlass: true, begin: rub, move: rub, end: rub)
    }

    private static func shape(_ context: WhiteboardToolContext, kind: WhiteboardMarkKind, origin: WhiteboardPoint,
                              size: WhiteboardSize, points: [WhiteboardPoint]) -> WhiteboardMark {
        WhiteboardMark(id: context.nextID, owner: .user, scope: .persistent, kind: kind, displayID: context.displayID,
                       origin: origin, size: size, points: points, style: context.style, seed: context.seed,
                       accessibleDescription: WhiteboardMark.defaultDescription(kind: kind, text: ""))
    }

    private static func frame(_ a: WhiteboardPoint, _ b: WhiteboardPoint) -> (origin: WhiteboardPoint, size: WhiteboardSize) {
        (WhiteboardPoint(x: min(a.x, b.x), y: min(a.y, b.y)),
         WhiteboardSize(width: abs(a.x - b.x), height: abs(a.y - b.y)))
    }
}

public struct WhiteboardHarnessReport: Equatable, Sendable {
    public var opened: Bool
    public var boardFillOpacity: Double
    public var chipFillOpacity: Double
    public var passiveEmptyGlassPassesThrough: Bool
    public var inkHitCaptures: Bool
    public var selectEmptyGlassPassesThrough: Bool
    public var armedRectangleCaptures: Bool
    public var kinds: [String]
    public var explanationKinds: [String]
    public var persisted: Bool
    public var clearedTurnKeepsPersistent: Bool
    public var userEditWins: Bool
    public var revealFractions: [Double]
    public var reducedMotionSnaps: Bool
    public var sketchStable: Bool
    public var zoomHoldsAnchor: Bool
    public var negativeOriginRoundTrip: Bool
    public var connectorFallsBack: Bool
    public var maxPresentedFillOpacity: Double
    public var chipAreaFraction: Double
    public var motionCuesHold: Bool

    public init(opened: Bool, boardFillOpacity: Double, chipFillOpacity: Double, passiveEmptyGlassPassesThrough: Bool,
                inkHitCaptures: Bool, selectEmptyGlassPassesThrough: Bool, armedRectangleCaptures: Bool,
                kinds: [String], explanationKinds: [String], persisted: Bool, clearedTurnKeepsPersistent: Bool,
                userEditWins: Bool, revealFractions: [Double], reducedMotionSnaps: Bool, sketchStable: Bool,
                zoomHoldsAnchor: Bool, negativeOriginRoundTrip: Bool, connectorFallsBack: Bool,
                maxPresentedFillOpacity: Double, chipAreaFraction: Double, motionCuesHold: Bool) {
        self.opened = opened
        self.boardFillOpacity = boardFillOpacity
        self.chipFillOpacity = chipFillOpacity
        self.passiveEmptyGlassPassesThrough = passiveEmptyGlassPassesThrough
        self.inkHitCaptures = inkHitCaptures
        self.selectEmptyGlassPassesThrough = selectEmptyGlassPassesThrough
        self.armedRectangleCaptures = armedRectangleCaptures
        self.kinds = kinds
        self.explanationKinds = explanationKinds
        self.persisted = persisted
        self.clearedTurnKeepsPersistent = clearedTurnKeepsPersistent
        self.userEditWins = userEditWins
        self.revealFractions = revealFractions
        self.reducedMotionSnaps = reducedMotionSnaps
        self.sketchStable = sketchStable
        self.zoomHoldsAnchor = zoomHoldsAnchor
        self.negativeOriginRoundTrip = negativeOriginRoundTrip
        self.connectorFallsBack = connectorFallsBack
        self.maxPresentedFillOpacity = maxPresentedFillOpacity
        self.chipAreaFraction = chipAreaFraction
        self.motionCuesHold = motionCuesHold
    }
}

public struct WhiteboardMotionReport: Equatable, Sendable {
    public var fadeMidOpacity: Double
    public var fadeStartOmitted: Bool
    public var zeroOpacityOmitted: Bool
    public var moveFrom: WhiteboardPoint
    public var moveTo: WhiteboardPoint
    public var moveMidpoint: WhiteboardPoint
    public var moveReducedEnd: WhiteboardPoint
    public var pulseOpacities: [Double]
    public var pulseReducedOpacity: Double
    public var revealArcHolds: Bool
    public var holds: Bool

    public init(fadeMidOpacity: Double, fadeStartOmitted: Bool, zeroOpacityOmitted: Bool,
                moveFrom: WhiteboardPoint, moveTo: WhiteboardPoint, moveMidpoint: WhiteboardPoint,
                moveReducedEnd: WhiteboardPoint, pulseOpacities: [Double], pulseReducedOpacity: Double,
                revealArcHolds: Bool, holds: Bool) {
        self.fadeMidOpacity = fadeMidOpacity
        self.fadeStartOmitted = fadeStartOmitted
        self.zeroOpacityOmitted = zeroOpacityOmitted
        self.moveFrom = moveFrom
        self.moveTo = moveTo
        self.moveMidpoint = moveMidpoint
        self.moveReducedEnd = moveReducedEnd
        self.pulseOpacities = pulseOpacities
        self.pulseReducedOpacity = pulseReducedOpacity
        self.revealArcHolds = revealArcHolds
        self.holds = holds
    }

    static func empty(revealArcHolds: Bool) -> WhiteboardMotionReport {
        WhiteboardMotionReport(
            fadeMidOpacity: -1, fadeStartOmitted: false, zeroOpacityOmitted: false,
            moveFrom: .zero, moveTo: .zero, moveMidpoint: .zero, moveReducedEnd: .zero,
            pulseOpacities: [], pulseReducedOpacity: -1, revealArcHolds: revealArcHolds, holds: false)
    }
}

/// Opens a glass session, draws through the reference tools, and checks the overlay contract.
/// No window, no capture, no private vault.
public enum WhiteboardOverlayHarness {
    public static let panel = WhiteboardSize(width: 1440, height: 900)

    public static func run() -> WhiteboardHarnessReport {
        let display = WhiteboardDisplayFrame(displayID: 2, globalX: -1920, globalY: -80, width: 1440, height: 900, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            return failed()
        }
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        let empty = WhiteboardPoint(x: 12, y: 12)
        let passive = session.policy(at: empty, panelSize: panel, tools: tools).ignoresMouseEvents

        drag(&session, tools: tools, tool: "rectangle", from: p(80, 90), to: p(280, 220))
        drag(&session, tools: tools, tool: "ellipse", from: p(320, 90), to: p(520, 230))
        drag(&session, tools: tools, tool: "diamond", from: p(560, 90), to: p(740, 250))
        drag(&session, tools: tools, tool: "arrow", from: p(80, 300), to: p(260, 420))
        drag(&session, tools: tools, tool: "line", from: p(300, 300), to: p(480, 360))
        ink(&session, tools: tools, points: [p(80, 500), p(120, 540), p(180, 520), p(240, 580)])
        drag(&session, tools: tools, tool: "text", from: p(600, 480), to: p(600, 480))
        drag(&session, tools: tools, tool: "note", from: p(780, 460), to: p(980, 640))
        _ = session.place(WhiteboardMark(
            id: "ring1", owner: .assistant, scope: .turn, kind: .ring, displayID: display.displayID,
            origin: p(200, 700), radius: 28, style: .glassStroke, seed: 9,
            accessibleDescription: "A ring on the glass"))
        var highlightStyle = WhiteboardStyle.glassStroke
        highlightStyle.fillOpacity = 0.18
        highlightStyle.fill = WhiteboardInkColor.orange.rawValue
        _ = session.place(WhiteboardMark(
            id: "wash1", owner: .assistant, scope: .turn, kind: .highlight, displayID: display.displayID,
            origin: p(400, 680), size: .init(width: 120, height: 48), style: highlightStyle, seed: 4,
            accessibleDescription: "A highlight on the glass"))
        _ = session.place(WhiteboardMark(
            id: "pt1", owner: .assistant, scope: .turn, kind: .point, displayID: display.displayID,
            origin: p(1100, 80), radius: 8, style: .glassStroke, seed: 6,
            accessibleDescription: "A point on the glass"))
        _ = session.place(WhiteboardMark(
            id: "badge1", owner: .assistant, scope: .turn, kind: .badge, displayID: display.displayID,
            origin: p(1100, 160), radius: 12, text: "Badge", style: .glassStroke, seed: 7,
            accessibleDescription: "Badge"))
        _ = session.place(WhiteboardMark(
            id: "pill1", owner: .assistant, scope: .turn, kind: .pill, displayID: display.displayID,
            origin: p(1100, 250), radius: 11, text: "Pill", style: .glassStroke, seed: 8,
            accessibleDescription: "Pill"))
        _ = session.place(WhiteboardMark(
            id: "under1", owner: .assistant, scope: .turn, kind: .underline, displayID: display.displayID,
            origin: p(980, 360), points: [p(980, 360), p(1180, 360)], style: .glassStroke, seed: 5,
            accessibleDescription: "A stroke on the glass"))

        let selectArmed = arm(&session, tools: tools, tool: "select", at: empty).ignoresMouseEvents
        let rectArmed = arm(&session, tools: tools, tool: "rectangle", at: empty).ignoresMouseEvents
        session.pointerDown(at: chipPoint(session, tools: tools, id: "done"), panelSize: panel, tools: tools)

        let inkPoint: WhiteboardPoint
        if let inkMark = session.marks.first(where: { $0.kind == .ink }), inkMark.points.count > 2 {
            inkPoint = session.camera.panelPoint(fromBoard: inkMark.points[2])
        } else {
            inkPoint = p(0, 0)
        }
        let inkCaptures = !session.policy(at: inkPoint, panelSize: panel, tools: tools).ignoresMouseEvents

        let beforeUndo = session.marks.count
        session.undo()
        let undoWorked = session.marks.count == beforeUndo - 1
        session.redo()
        let redoWorked = session.marks.count == beforeUndo

        let encoded = session.encode()
        let restored = encoded.flatMap { try? WhiteboardOverlaySession.restore($0).get() }
        let persisted = restored?.marks.map(\.id) == session.marks.map(\.id)
            && restored?.projection().type == WhiteboardSceneProjection.typeName

        let local = p(100, 40)
        let global = session.global(local)
        let back = WhiteboardCoordinates.local(fromGlobal: global, display: display)
        let normal = session.normalized(local)
        let fromNormal = WhiteboardCoordinates.local(fromNormalized: normal, display: display)
        let roundTrip = abs(back.x - local.x) < 0.001 && abs(back.y - local.y) < 0.001
            && abs(fromNormal.x - local.x) < 0.001 && global.x < 0

        let anchor = p(400, 300)
        let boardBefore = session.camera.boardPoint(fromPanel: anchor)
        session.zoom(by: 1.5, around: anchor)
        let boardAfter = session.camera.boardPoint(fromPanel: anchor)
        let zoomHolds = abs(boardBefore.x - boardAfter.x) < 0.01 && abs(boardBefore.y - boardAfter.y) < 0.01

        let sketchA = WhiteboardSketch.stroke([p(0, 0), p(80, 0), p(80, 40)], seed: 42, roughness: 0.8, weight: 3)
        let sketchB = WhiteboardSketch.stroke([p(0, 0), p(80, 0), p(80, 40)], seed: 42, roughness: 0.8, weight: 3)
        let clean = WhiteboardSketch.stroke([p(0, 0), p(80, 0)], seed: 42, roughness: 0, weight: 3)
        let sketchStable = sketchA == sketchB && sketchA.count > 3 && clean.count == 2

        var revealSession = session
        revealSession.setReduceMotion(false)
        _ = revealSession.addCue(WhiteboardCue(id: "cue1", markID: "ring1", atMs: 0, durationMs: 400, kind: .reveal))
        revealSession.setPlayhead(ms: 0)
        let atStart = revealSession.presentedMarks().first { $0.id == "ring1" } == nil
        revealSession.setPlayhead(ms: 200)
        let midCount = revealSession.presentedMarks().first { $0.id == "ring1" }?.points.count ?? 0
        revealSession.setPlayhead(ms: 400)
        let endCount = revealSession.presentedMarks().first { $0.id == "ring1" }?.points.count ?? 0
        revealSession.setReduceMotion(true)
        revealSession.setPlayhead(ms: 40)
        let snapped = (revealSession.presentedMarks().first { $0.id == "ring1" }?.points.count ?? 0) == endCount

        let locked = session.marks.first { $0.kind == .rectangle }
        var userWins = false
        if let locked, let vertex = session.presentedMarks().first(where: { $0.id == locked.id })?.points.first {
            let nudged = WhiteboardPoint(x: vertex.x + 16, y: vertex.y)
            session.pointerDown(at: vertex, panelSize: panel, tools: tools)
            session.pointerMove(to: nudged, tools: tools)
            session.pointerUp(at: nudged, tools: tools)
            let kept = session.marks.first { $0.id == locked.id }
            var attack = locked
            attack.owner = .assistant
            attack.revision = (kept?.revision ?? 1) + 1
            attack.origin = p(0, 0)
            let result = session.adopt([attack])
            userWins = result.conflicts.contains(locked.id) && kept?.userLocked == true
                && session.marks.first { $0.id == locked.id }?.origin != p(0, 0)
        }

        let measured = session.snapshot(panelSize: panel, tools: tools, pointer: empty)
        let maxPresentedFillOpacity = measured.marks.map(\.fillOpacity).max() ?? 0
        let chipAreaFraction = (measured.chip.frame.width * measured.chip.frame.height) / (panel.width * panel.height)
        let fillsWithinLimit = measured.boardFillOpacity == 0
            && measured.marks.allSatisfy { $0.fillOpacity <= WhiteboardLimits.maxFillOpacity }
        let kinds = session.marks.map(\.kind.rawValue)
        let explanation = Array(Set(session.projection().objects.map(\.explanationKind))).sorted()
        let persistent = session.marks.filter { $0.scope == .persistent }.count
        _ = session.clear(scope: .turn)
        let keptPersistent = session.marks.allSatisfy { $0.scope == .persistent } && session.marks.count == persistent

        let missing = WhiteboardMark(id: "link", kind: .connector, displayID: display.displayID, fromID: "missingA", toID: "missingB",
                                     style: .glassStroke, accessibleDescription: "A connector on the glass")
        _ = session.place(missing)
        let connectorHidden = session.presentedMarks().first { $0.id == "link" }?.points.isEmpty != false
        let chipIsSmall = chipAreaFraction < 0.25
        let motion = motion()

        return WhiteboardHarnessReport(
            opened: session.isOpen && undoWorked && redoWorked && chipIsSmall && fillsWithinLimit,
            boardFillOpacity: measured.boardFillOpacity,
            chipFillOpacity: WhiteboardChromePolicy.chipFillOpacity,
            passiveEmptyGlassPassesThrough: passive,
            inkHitCaptures: inkCaptures,
            selectEmptyGlassPassesThrough: selectArmed,
            armedRectangleCaptures: !rectArmed,
            kinds: kinds,
            explanationKinds: explanation,
            persisted: persisted,
            clearedTurnKeepsPersistent: keptPersistent,
            userEditWins: userWins,
            revealFractions: [atStart ? 0 : 1, Double(midCount), Double(endCount)],
            reducedMotionSnaps: snapped && atStart && midCount > 1 && midCount < endCount,
            sketchStable: sketchStable,
            zoomHoldsAnchor: zoomHolds,
            negativeOriginRoundTrip: roundTrip,
            connectorFallsBack: connectorHidden,
            maxPresentedFillOpacity: maxPresentedFillOpacity,
            chipAreaFraction: chipAreaFraction,
            motionCuesHold: motion.holds)
    }

    /// Fade, move, and pulse on a fresh session, plus the arc-length reveal prefix.
    /// The samples are presentation results: a zero opacity is absent, not drawn at opacity 0.
    public static func motion() -> WhiteboardMotionReport {
        let from = p(0, 0)
        let to = p(80, 40)
        let reveal = WhiteboardMotion.prefix([p(0, 0), p(10, 0), p(10, 10)], fraction: 0.5)
        let revealArcHolds = reveal.count == 2 && abs(reveal[1].x - 10) < 0.001 && abs(reveal[1].y) < 0.001
        let display = WhiteboardDisplayFrame(displayID: 9, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            return WhiteboardMotionReport.empty(revealArcHolds: revealArcHolds)
        }
        var fadeStyle = WhiteboardStyle()
        fadeStyle.opacity = 0.8
        var zeroStyle = WhiteboardStyle()
        zeroStyle.opacity = 0
        guard session.place(WhiteboardMark(
            id: "fade", kind: .rectangle, displayID: display.displayID, origin: p(20, 30),
            size: .init(width: 24, height: 16), style: fadeStyle)),
              session.addCue(WhiteboardCue(id: "fadeCue", markID: "fade", atMs: 100, durationMs: 200, easing: .linear, kind: .fade)),
              session.place(WhiteboardMark(
                id: "zero", kind: .rectangle, displayID: display.displayID, origin: p(60, 30),
                size: .init(width: 16, height: 16), style: zeroStyle)),
              session.place(WhiteboardMark(
                id: "move", kind: .rectangle, displayID: display.displayID, origin: p(0, 0),
                size: .init(width: 12, height: 12))),
              session.addCue(WhiteboardCue(
                id: "moveCue", markID: "move", atMs: 0, durationMs: 100, easing: .linear, kind: .move, from: from, to: to)),
              session.place(WhiteboardMark(
                id: "pulse", kind: .rectangle, displayID: display.displayID, origin: p(200, 40),
                size: .init(width: 18, height: 14))),
              session.addCue(WhiteboardCue(
                id: "pulseCue", markID: "pulse", atMs: 0, durationMs: 100, easing: .linear, kind: .pulse))
        else { return WhiteboardMotionReport.empty(revealArcHolds: revealArcHolds) }

        session.setPlayhead(ms: 100)
        let fadeStartOmitted = session.presentedMarks().contains { $0.id == "fade" } == false
        session.setPlayhead(ms: 200)
        let fadeMid = session.presentedMarks().first { $0.id == "fade" }?.opacity ?? -1
        let zeroOmitted = session.presentedMarks().contains { $0.id == "zero" } == false
        session.setPlayhead(ms: 50)
        let midpoint = session.presentedMarks().first { $0.id == "move" }.map { WhiteboardPoint(x: $0.bounds.x, y: $0.bounds.y) } ?? .zero
        var pulses: [Double] = []
        for time in [0.0, 25, 50, 75, 100] {
            session.setPlayhead(ms: time)
            pulses.append(session.presentedMarks().first { $0.id == "pulse" }?.opacity ?? -1)
        }
        session.setReduceMotion(true)
        session.setPlayhead(ms: 40)
        let reducedEnd = session.presentedMarks().first { $0.id == "move" }.map { WhiteboardPoint(x: $0.bounds.x, y: $0.bounds.y) } ?? .zero
        let pulseReduced = session.presentedMarks().first { $0.id == "pulse" }?.opacity ?? -1
        let fadeHolds = fadeStartOmitted && zeroOmitted && abs(fadeMid - 0.4) < 0.001
        let moveHolds = abs(midpoint.x - 40) < 0.001 && abs(midpoint.y - 20) < 0.001
            && abs(reducedEnd.x - to.x) < 0.001 && abs(reducedEnd.y - to.y) < 0.001
        let pulseSpan = (pulses.max() ?? 0) - (pulses.min() ?? 1)
        let pulseHolds = pulses.count == 5 && pulses.allSatisfy { (0.75...1).contains($0) }
            && pulseSpan > 0.2 && abs(pulseReduced - 1) < 0.001
        return WhiteboardMotionReport(
            fadeMidOpacity: fadeMid, fadeStartOmitted: fadeStartOmitted, zeroOpacityOmitted: zeroOmitted,
            moveFrom: from, moveTo: to, moveMidpoint: midpoint, moveReducedEnd: reducedEnd,
            pulseOpacities: pulses, pulseReducedOpacity: pulseReduced, revealArcHolds: revealArcHolds,
            holds: fadeHolds && moveHolds && pulseHolds && revealArcHolds)
    }

    private static func failed() -> WhiteboardHarnessReport {
        WhiteboardHarnessReport(opened: false, boardFillOpacity: -1, chipFillOpacity: -1,
                                passiveEmptyGlassPassesThrough: false, inkHitCaptures: false,
                                selectEmptyGlassPassesThrough: false, armedRectangleCaptures: false,
                                kinds: [], explanationKinds: [], persisted: false, clearedTurnKeepsPersistent: false,
                                userEditWins: false, revealFractions: [], reducedMotionSnaps: false, sketchStable: false,
                                zoomHoldsAnchor: false, negativeOriginRoundTrip: false, connectorFallsBack: false,
                                maxPresentedFillOpacity: 1, chipAreaFraction: 1, motionCuesHold: false)
    }

    private static func p(_ x: Double, _ y: Double) -> WhiteboardPoint { WhiteboardPoint(x: x, y: y) }

    private static func drag(_ session: inout WhiteboardOverlaySession, tools: WhiteboardToolRegistry,
                             tool: String, from: WhiteboardPoint, to: WhiteboardPoint) {
        let button = chipPoint(session, tools: tools, id: "tool:\(tool)")
        session.pointerDown(at: button, panelSize: panel, tools: tools)
        session.pointerUp(at: button, tools: tools)
        session.pointerDown(at: from, panelSize: panel, tools: tools)
        session.pointerMove(to: WhiteboardPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2), tools: tools)
        session.pointerUp(at: to, tools: tools)
    }

    private static func ink(_ session: inout WhiteboardOverlaySession, tools: WhiteboardToolRegistry, points: [WhiteboardPoint]) {
        guard let first = points.first else { return }
        let button = chipPoint(session, tools: tools, id: "tool:ink")
        session.pointerDown(at: button, panelSize: panel, tools: tools)
        session.pointerUp(at: button, tools: tools)
        session.pointerDown(at: first, panelSize: panel, tools: tools)
        for point in points.dropFirst() {
            session.pointerMove(to: point, tools: tools)
        }
        session.pointerUp(at: points[points.count - 1], tools: tools)
    }

    @discardableResult
    private static func arm(_ session: inout WhiteboardOverlaySession, tools: WhiteboardToolRegistry,
                            tool: String, at point: WhiteboardPoint) -> WhiteboardChromePolicy {
        let button = chipPoint(session, tools: tools, id: "tool:\(tool)")
        session.pointerDown(at: button, panelSize: panel, tools: tools)
        session.pointerUp(at: button, tools: tools)
        return session.policy(at: point, panelSize: panel, tools: tools)
    }

    private static func chipPoint(_ session: WhiteboardOverlaySession, tools: WhiteboardToolRegistry, id: String) -> WhiteboardPoint {
        let layout = session.chipLayout(panelSize: panel, tools: tools)
        let frame = layout.buttons.first { $0.id == id }?.frame ?? layout.frame
        return WhiteboardPoint(x: frame.midX, y: frame.midY)
    }
}
