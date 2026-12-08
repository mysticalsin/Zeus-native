import Foundation
import Testing
@testable import ZeusCore

@Suite struct WhiteboardOverlayTests {
    @Test func glassBoardHasNoFillAndEmptySpacePassesClicks() {
        let report = WhiteboardOverlayHarness.run()
        #expect(report.opened)
        #expect(report.boardFillOpacity == 0)
        #expect(report.maxPresentedFillOpacity <= WhiteboardLimits.maxFillOpacity)
        #expect(report.chipAreaFraction < 0.25)
        #expect(report.chipFillOpacity < 0.5)
        #expect(WhiteboardChromePolicy.panelIsOpaque == false)
        #expect(WhiteboardChromePolicy.canBecomeMain == false)
        #expect(report.passiveEmptyGlassPassesThrough)
        #expect(report.inkHitCaptures)
        #expect(report.selectEmptyGlassPassesThrough)
        #expect(report.armedRectangleCaptures == false)
        let editingGlass = WhiteboardChromePolicy.resolve(interaction: .editingText, hit: .none, capturesEmptyGlass: false)
        let editingInk = WhiteboardChromePolicy.resolve(interaction: .editingText, hit: .mark("w1"), capturesEmptyGlass: false)
        #expect(editingGlass.ignoresMouseEvents)
        #expect(editingGlass.canBecomeKey == false)
        #expect(editingGlass.boardFillOpacity == 0)
        #expect(editingInk.ignoresMouseEvents == false)
        #expect(editingInk.canBecomeKey)
    }

    @Test func harnessDrawsPersistsClearsAndKeepsTheDesktopContract() {
        let report = WhiteboardOverlayHarness.run()
        #expect(report.kinds.contains("rectangle"))
        #expect(report.kinds.contains("ellipse"))
        #expect(report.kinds.contains("diamond"))
        #expect(report.kinds.contains("arrow"))
        #expect(report.kinds.contains("line"))
        #expect(report.kinds.contains("ink"))
        #expect(report.kinds.contains("label"))
        #expect(report.kinds.contains("card"))
        #expect(report.kinds.contains("ring"))
        #expect(report.kinds.contains("highlight"))
        #expect(report.kinds.contains("point"))
        #expect(report.kinds.contains("badge"))
        #expect(report.kinds.contains("pill"))
        #expect(report.kinds.contains("underline"))
        #expect(report.explanationKinds.contains("roundedRectangle"))
        #expect(report.explanationKinds.contains("path"))
        #expect(report.explanationKinds.contains("arrow"))
        #expect(report.explanationKinds.contains("label"))
        #expect(report.explanationKinds.contains("card"))
        #expect(report.explanationKinds.contains("ring"))
        #expect(report.explanationKinds.contains("highlight"))
        #expect(report.explanationKinds.contains("point"))
        #expect(report.explanationKinds.contains("badge"))
        #expect(report.explanationKinds.contains("underline"))
        #expect(report.persisted)
        #expect(report.clearedTurnKeepsPersistent)
        #expect(report.userEditWins)
        #expect(report.connectorFallsBack)
        #expect(report.zoomHoldsAnchor)
        #expect(report.negativeOriginRoundTrip)
        #expect(report.sketchStable)
        #expect(report.reducedMotionSnaps)
        #expect(report.motionCuesHold)
    }

    @Test func fadeMoveAndPulseHonorOpacityAndReducedMotion() {
        let report = WhiteboardOverlayHarness.motion()
        #expect(report.fadeStartOmitted)
        #expect(report.zeroOpacityOmitted)
        #expect(abs(report.fadeMidOpacity - 0.4) < 0.001)
        let midX = (report.moveFrom.x + report.moveTo.x) / 2
        let midY = (report.moveFrom.y + report.moveTo.y) / 2
        #expect(abs(report.moveMidpoint.x - midX) < 0.001)
        #expect(abs(report.moveMidpoint.y - midY) < 0.001)
        #expect(abs(report.moveReducedEnd.x - report.moveTo.x) < 0.001)
        #expect(abs(report.moveReducedEnd.y - report.moveTo.y) < 0.001)
        #expect(report.pulseOpacities.allSatisfy { (0.75...1).contains($0) })
        #expect((report.pulseOpacities.max() ?? 0) - (report.pulseOpacities.min() ?? 0) > 0.2)
        #expect(abs(report.pulseReducedOpacity - 1) < 0.001)
        #expect(report.revealArcHolds)
        #expect(report.holds)
    }

    @Test func labelPlacementPrefersAboveAvoidsMarksAndCompactsInsideTheDisplay() {
        let display = WhiteboardRect(x: 0, y: 0, width: 400, height: 300)
        let anchor = WhiteboardPoint(x: 200, y: 150)
        let size = WhiteboardSize(width: 40, height: 20)
        let clear = WhiteboardLabelPlacement.place(anchor: anchor, size: size, display: display, occupied: [], reduceMotion: false)
        let snapped = WhiteboardLabelPlacement.place(anchor: anchor, size: size, display: display, occupied: [], reduceMotion: true)
        let again = WhiteboardLabelPlacement.place(anchor: anchor, size: size, display: display, occupied: [])
        #expect(clear.compact == false)
        #expect(snapped == clear)
        #expect(again == clear)
        #expect(abs(clear.bounds.x - 180) < 0.001)
        #expect(abs(clear.bounds.y - (150 - WhiteboardLabelPlacement.gap - 20)) < 0.001)

        let blocked = WhiteboardLabelPlacement.place(anchor: anchor, size: size, display: display, occupied: [display])
        #expect(blocked.compact)
        #expect(display.contains(blocked.bounds))
        #expect(abs(blocked.bounds.x - clear.bounds.x) < 0.001)
        #expect(abs(blocked.bounds.y - clear.bounds.y) < 0.001)

        let wide = WhiteboardRect(x: 0, y: 0, width: 400, height: 400)
        let center = WhiteboardPoint(x: 200, y: 200)
        let above = WhiteboardRect(x: 196, y: 178, width: 8, height: 8)
        let below = WhiteboardRect(x: 196, y: 214, width: 8, height: 8)
        let left = WhiteboardRect(x: 168, y: 196, width: 8, height: 8)
        let right = WhiteboardRect(x: 224, y: 196, width: 8, height: 8)
        let diagonal = WhiteboardLabelPlacement.place(
            anchor: center, size: size, display: wide, occupied: [above, below, left, right])
        #expect(diagonal.compact == false)
        #expect(abs(diagonal.bounds.x - 152) < 0.001)
        #expect(abs(diagonal.bounds.y - 172) < 0.001)

        let small = WhiteboardRect(x: 0, y: 0, width: 100, height: 80)
        let huge = WhiteboardLabelPlacement.place(
            anchor: WhiteboardPoint(x: 50, y: 40), size: WhiteboardSize(width: 240, height: 90), display: small, occupied: [])
        #expect(huge.compact)
        #expect(small.contains(huge.bounds))
        #expect(huge.bounds.width <= small.width + 0.001)
        #expect(huge.bounds.height <= small.height + 0.001)

        let offscreen = WhiteboardLabelPlacement.place(
            anchor: WhiteboardPoint(x: -40, y: 20), size: WhiteboardSize(width: 36, height: 28), display: display, occupied: [])
        #expect(offscreen.compact)
        #expect(display.contains(offscreen.bounds))
    }

    @Test func presentedLabelsBadgesAndPillsUsePlacedBounds() {
        let display = WhiteboardDisplayFrame(displayID: 4, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        let hi = WhiteboardMark.textSize("Hi")
        let badgeText = WhiteboardMark.textSize("Badge")
        let pillText = WhiteboardMark.textSize("Pill")
        let no = WhiteboardMark.textSize("No")
        let blockedAnchor = WhiteboardPoint(x: 600, y: 220)
        let above = WhiteboardRect(
            x: blockedAnchor.x - no.width / 2,
            y: blockedAnchor.y - WhiteboardLabelPlacement.gap - no.height,
            width: no.width, height: no.height)
        let placedBlock = session.place(WhiteboardMark(
            id: "block", kind: .rectangle, displayID: display.displayID,
            origin: WhiteboardPoint(x: above.x, y: above.y),
            size: WhiteboardSize(width: above.width, height: above.height)))
        let placedHi = session.place(WhiteboardMark(
            id: "hi", kind: .label, displayID: display.displayID, origin: WhiteboardPoint(x: 120, y: 140), text: "Hi"))
        let placedBadge = session.place(WhiteboardMark(
            id: "badge", kind: .badge, displayID: display.displayID, origin: WhiteboardPoint(x: 360, y: 180),
            radius: 10, text: "Badge"))
        let placedPill = session.place(WhiteboardMark(
            id: "pill", kind: .pill, displayID: display.displayID, origin: WhiteboardPoint(x: 360, y: 320),
            radius: 9, text: "Pill"))
        let placedNo = session.place(WhiteboardMark(
            id: "no", kind: .label, displayID: display.displayID, origin: blockedAnchor, text: "No"))
        let placedOff = session.place(WhiteboardMark(
            id: "off", kind: .label, displayID: display.displayID, origin: WhiteboardPoint(x: -40, y: 80), text: "Off"))
        #expect(placedBlock)
        #expect(placedHi)
        #expect(placedBadge)
        #expect(placedPill)
        #expect(placedNo)
        #expect(placedOff)

        let marks = session.presentedMarks()
        let hiBounds = marks.first { $0.id == "hi" }?.bounds
        let badgeBounds = marks.first { $0.id == "badge" }?.bounds
        let pillBounds = marks.first { $0.id == "pill" }?.bounds
        let blocked = marks.first { $0.id == "no" }?.bounds
        let off = marks.first { $0.id == "off" }?.bounds
        let glass = WhiteboardRect(x: 0, y: 0, width: display.width, height: display.height)
        #expect(hiBounds != nil)
        #expect(badgeBounds != nil)
        #expect(pillBounds != nil)
        #expect(blocked != nil)
        #expect(off != nil)
        if let hiBounds {
            #expect(abs(hiBounds.x - (120 - hi.width / 2)) < 0.01)
            #expect(abs(hiBounds.y - (140 - WhiteboardLabelPlacement.gap - hi.height)) < 0.01)
            #expect(glass.contains(hiBounds))
        }
        if let badgeBounds {
            #expect(abs(badgeBounds.x - (360 - badgeText.width / 2)) < 0.01)
            #expect(abs(badgeBounds.y - (180 - WhiteboardLabelPlacement.gap - badgeText.height)) < 0.01)
        }
        if let pillBounds {
            #expect(abs(pillBounds.x - (360 - pillText.width / 2)) < 0.01)
            #expect(abs(pillBounds.y - (320 - WhiteboardLabelPlacement.gap - pillText.height)) < 0.01)
        }
        if let blocked {
            #expect(abs(blocked.x - above.x) < 0.01)
            #expect(abs(blocked.y - (blockedAnchor.y + WhiteboardLabelPlacement.gap)) < 0.01)
        }
        if let off {
            #expect(glass.contains(off))
            #expect(off.x >= -0.001)
        }
        let before = marks.first { $0.id == "hi" }?.bounds
        session.setReduceMotion(true)
        let after = session.presentedMarks().first { $0.id == "hi" }?.bounds
        #expect(before == after)
    }

    @Test func explanationDraftUsesOnlyAllowedGeometryKeys() {
        let rectangle = WhiteboardMark(
            id: "rect", kind: .rectangle, displayID: 1, origin: WhiteboardPoint(x: 10, y: 20),
            size: WhiteboardSize(width: 40, height: 24), radius: 0)
        let arrow = WhiteboardMark(
            id: "arrow", kind: .arrow, displayID: 1, size: WhiteboardSize(width: 12, height: 12),
            points: [WhiteboardPoint(x: 0, y: 0), WhiteboardPoint(x: 30, y: 10)])
        let label = WhiteboardMark(
            id: "label", kind: .label, displayID: 1, origin: WhiteboardPoint(x: 4, y: 6),
            size: WhiteboardSize(width: 40, height: 18), radius: 6, text: "Hello")
        let connector = WhiteboardMark(
            id: "link", kind: .connector, displayID: 1,
            points: [WhiteboardPoint(x: 0, y: 0), WhiteboardPoint(x: 8, y: 8)],
            fromID: "rect", toID: "arrow")
        let ink = WhiteboardMark(
            id: "ink", kind: .ink, displayID: 1,
            points: [WhiteboardPoint(x: 0, y: 0), WhiteboardPoint(x: 8, y: 4), WhiteboardPoint(x: 12, y: 9)],
            radius: 4)
        let rectangleDraft = WhiteboardExplanationDraft(mark: rectangle)
        let arrowDraft = WhiteboardExplanationDraft(mark: arrow)
        let labelDraft = WhiteboardExplanationDraft(mark: label)
        let connectorDraft = WhiteboardExplanationDraft(mark: connector)
        let inkDraft = WhiteboardExplanationDraft(mark: ink)
        #expect(rectangleDraft?.kind == "roundedRectangle")
        #expect(rectangleDraft?.space == "canvas")
        #expect(rectangleDraft?.geometryKeys == Set(["size"]))
        #expect(rectangleDraft?.size?.x == 40)
        #expect(rectangleDraft?.size?.y == 24)
        #expect(rectangleDraft?.size?.z == 0)
        #expect(arrowDraft?.kind == "arrow")
        #expect(arrowDraft?.space == "canvas")
        #expect(arrowDraft?.geometryKeys == Set(["points"]))
        #expect(arrowDraft?.points?.count == 2)
        #expect(arrowDraft?.points?.allSatisfy { $0.z == 0 } == true)
        #expect(arrowDraft?.size == nil)
        #expect(labelDraft?.kind == "label")
        #expect(labelDraft?.space == "canvas")
        #expect(labelDraft?.geometryKeys.isEmpty == true)
        #expect(connectorDraft?.kind == "connector")
        #expect(connectorDraft?.space == "canvas")
        #expect(connectorDraft?.geometryKeys == Set(["fromID", "toID"]))
        #expect(connectorDraft?.fromID == "rect")
        #expect(connectorDraft?.toID == "arrow")
        #expect(connectorDraft?.points == nil)
        #expect(inkDraft?.kind == "path")
        #expect(inkDraft?.space == "canvas")
        #expect(inkDraft?.geometryKeys == Set(["points"]))
        #expect((inkDraft?.points?.count ?? 0) >= 2)
        #expect(inkDraft?.points?.allSatisfy { $0.z == 0 } == true)
        #expect(inkDraft?.radius == nil)

        let highlight = WhiteboardMark(
            id: "wash", kind: .highlight, displayID: 1, origin: WhiteboardPoint(x: 2, y: 3),
            size: WhiteboardSize(width: 20, height: 10), radius: 4)
        let highlightDraft = WhiteboardExplanationDraft(mark: highlight)
        #expect(highlightDraft?.geometryKeys == Set(["radius", "size"]))
        #expect(highlightDraft?.size?.z == 0)
        let pill = WhiteboardMark(id: "pill", kind: .pill, displayID: 1, radius: 14, text: "Pill")
        let pillDraft = WhiteboardExplanationDraft(mark: pill)
        #expect(pillDraft?.kind == "badge")
        #expect(pillDraft?.geometryKeys == Set(["radius"]))
        #expect(pillDraft?.radius == 14)
        let ellipse = WhiteboardMark(
            id: "ellipse", kind: .ellipse, displayID: 1, origin: .zero, size: WhiteboardSize(width: 40, height: 20))
        let ellipseDraft = WhiteboardExplanationDraft(mark: ellipse)
        #expect(ellipseDraft?.kind == "path")
        #expect(ellipseDraft?.geometryKeys == Set(["points"]))
        #expect((ellipseDraft?.points?.count ?? 0) >= 2)

        #expect(WhiteboardExplanationDraft(mark: WhiteboardMark(
            id: "flat", kind: .rectangle, displayID: 1, size: WhiteboardSize(width: 0, height: 10))) == nil)
        #expect(WhiteboardExplanationDraft(mark: WhiteboardMark(
            id: "short", kind: .arrow, displayID: 1, points: [WhiteboardPoint(x: 0, y: 0)])) == nil)
        #expect(WhiteboardExplanationDraft(mark: WhiteboardMark(
            id: "same", kind: .arrow, displayID: 1,
            points: [WhiteboardPoint(x: 1, y: 1), WhiteboardPoint(x: 1, y: 1)])) == nil)
        #expect(WhiteboardExplanationDraft(mark: WhiteboardMark(
            id: "dot", kind: .point, displayID: 1, radius: 0)) == nil)
        #expect(WhiteboardExplanationDraft(mark: WhiteboardMark(
            id: "loop", kind: .connector, displayID: 1, fromID: "rect", toID: "rect")) == nil)
    }

    @Test func revealFollowsArcLengthAndReducedMotionSnaps() {
        let points = [
            WhiteboardPoint(x: 0, y: 0), WhiteboardPoint(x: 10, y: 0), WhiteboardPoint(x: 10, y: 10),
        ]
        let start = WhiteboardMotion.prefix(points, fraction: 0)
        let half = WhiteboardMotion.prefix(points, fraction: 0.5)
        let end = WhiteboardMotion.prefix(points, fraction: 1)
        #expect(start.count == 1)
        #expect(half.count == 2)
        #expect(abs(half[1].x - 10) < 0.001)
        #expect(abs(half[1].y - 0) < 0.001)
        #expect(end.count == 3)
        let cue = WhiteboardCue(id: "c", markID: "m", atMs: 100, durationMs: 200, kind: .reveal)
        #expect(WhiteboardMotion.fraction(nowMs: 100, cue: cue, reduceMotion: false) == 0)
        #expect(WhiteboardMotion.fraction(nowMs: 200, cue: cue, reduceMotion: false) == 0.5)
        #expect(WhiteboardMotion.fraction(nowMs: 140, cue: cue, reduceMotion: true) == 1)
        #expect(WhiteboardMotion.fraction(nowMs: 90, cue: cue, reduceMotion: true) == 0)
    }

    @Test func opaquePaperFillIsRejectedAndProjectionStaysOnTheOverlayContract() {
        var style = WhiteboardStyle.glassStroke
        style.fillOpacity = 1
        #expect(style.isValid == false)
        #expect(WhiteboardInkColor.allowed("white") == false)
        let display = WhiteboardDisplayFrame(displayID: 3, globalX: -800, globalY: 20, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        #expect(session.place(WhiteboardMark(id: "box", kind: .frame, displayID: 3, origin: .init(x: 10, y: 12),
                                            size: .init(width: 40, height: 24))) == true)
        let projection = session.projection()
        #expect(projection.type == "zeus.whiteboard.overlay")
        #expect(projection.version == 1)
        #expect(projection.space == "overlayLocalTopLeftYDown")
        #expect(projection.objects.first?.explanationKind == "roundedRectangle")
        #expect(projection.objects.first?.hostKind == "frame")
        var attack = projection
        attack.objects[0].origin = [0, 0]
        attack.objects[0].owner = "assistant"
        attack.objects[0].revision = 99
        let adopted = session.adopt(projection: attack)
        #expect(adopted.conflicts.contains("box"))
        #expect(session.marks.first?.origin.x == 10)
        let bad = WhiteboardOverlaySession.restore(Data("{\"type\":\"drawexcal\",\"version\":1}".utf8))
        if case .failure(let error) = bad { #expect(error == .malformed || error == .unknownVersion) }
    }

    @Test func coordinatesRoundTripThroughGlobalAndNormalizedSpace() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: -1920, globalY: -100, width: 1920, height: 1080, backingScale: 2)
        let local = WhiteboardPoint(x: 100, y: 40)
        let global = WhiteboardCoordinates.global(fromLocal: local, display: display)
        let back = WhiteboardCoordinates.local(fromGlobal: global, display: display)
        #expect(abs(global.x - (-1820)) < 0.001)
        #expect(abs(global.y - (-100 + 1080 - 40)) < 0.001)
        #expect(abs(back.x - 100) < 0.001)
        #expect(abs(back.y - 40) < 0.001)
        let normal = WhiteboardCoordinates.normalized(fromLocal: local, display: display)
        let restored = WhiteboardCoordinates.local(fromNormalized: normal, display: display)
        #expect(abs(normal.x - 100 / 1920) < 0.000_001)
        #expect(abs(restored.y - 40) < 0.001)
        let camera = WhiteboardCamera.identity.zoomed(by: 2, around: local)
        let held = camera.boardPoint(fromPanel: local)
        #expect(abs(held.x - local.x) < 0.001)
        #expect(abs(held.y - local.y) < 0.001)
    }

    @Test func editorHitCoversTheFieldAndEmptyGlassIsNotKey() {
        let callout = WhiteboardRect(x: 40, y: 40, width: 24, height: 16)
        let field = WhiteboardEditorFrame.bounds(around: callout)
        let extra = WhiteboardPoint(x: callout.maxX + 10, y: callout.midY)
        #expect(callout.contains(extra) == false)
        #expect(field.contains(extra))
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        let panel = WhiteboardSize(width: 800, height: 600)
        let textButton = session.chipLayout(panelSize: panel, tools: tools).buttons.first { $0.id == "tool:text" }
        guard let textButton else {
            Issue.record("text tool was not registered")
            return
        }
        let textHit = WhiteboardPoint(x: textButton.frame.midX, y: textButton.frame.midY)
        session.pointerDown(at: textHit, panelSize: panel, tools: tools)
        session.pointerUp(at: textHit, tools: tools)
        let anchor = WhiteboardPoint(x: 50, y: 80)
        session.pointerDown(at: anchor, panelSize: panel, tools: tools)
        session.pointerUp(at: anchor, tools: tools)
        #expect(session.interaction == .editingText)
        guard let id = session.editingID, let shown = session.presentedMarks().first(where: { $0.id == id }) else {
            Issue.record("text mark was not placed")
            return
        }
        let editor = WhiteboardEditorFrame.bounds(around: shown.bounds)
        let wider = WhiteboardPoint(x: min(editor.maxX - 1, shown.bounds.maxX + 8), y: shown.bounds.midY)
        #expect(editor.contains(wider))
        #expect(session.hit(panel: wider, panelSize: panel, tools: tools, editorBounds: editor) == .mark(id))
        let onField = session.policy(at: wider, panelSize: panel, tools: tools, editorBounds: editor)
        let empty = session.policy(at: WhiteboardPoint(x: 12, y: 12), panelSize: panel, tools: tools, editorBounds: editor)
        #expect(onField.ignoresMouseEvents == false)
        #expect(onField.canBecomeKey)
        #expect(empty.ignoresMouseEvents)
        #expect(empty.canBecomeKey == false)
    }

    @Test func adoptedMarkKeepsItsIDWhenTheNextStrokeIsDrawn() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        let kept = WhiteboardMark(id: "w1", kind: .line, displayID: 1,
                                  points: [WhiteboardPoint(x: 10, y: 10), WhiteboardPoint(x: 40, y: 10)],
                                  accessibleDescription: "A stroke on the glass")
        let adopted = session.adopt([kept])
        #expect(adopted.applied == ["w1"])
        let panel = WhiteboardSize(width: 800, height: 600)
        let inkButton = session.chipLayout(panelSize: panel, tools: tools).buttons.first { $0.id == "tool:ink" }
        guard let inkButton else {
            Issue.record("ink tool was not registered")
            return
        }
        let inkHit = WhiteboardPoint(x: inkButton.frame.midX, y: inkButton.frame.midY)
        session.pointerDown(at: inkHit, panelSize: panel, tools: tools)
        session.pointerUp(at: inkHit, tools: tools)
        session.pointerDown(at: WhiteboardPoint(x: 100, y: 100), panelSize: panel, tools: tools)
        session.pointerMove(to: WhiteboardPoint(x: 160, y: 140), tools: tools)
        session.pointerUp(at: WhiteboardPoint(x: 180, y: 160), tools: tools)
        #expect(session.marks.contains { $0.id == "w1" && $0.kind == .line })
        #expect(session.marks.contains { $0.id == "w2" })
    }

    @Test func chipSitsAboveTheDockAndHidingClearsAnArmedTool() {
        let panel = WhiteboardSize(width: 1440, height: 900)
        let visible = WhiteboardRect(x: 0, y: 24, width: 1440, height: 780)
        let layout = WhiteboardChipLayout.layout(panel: panel, buttons: [("done", "Done"), ("tool:rectangle", "Rect")], visible: visible)
        #expect(layout.frame.maxY <= visible.maxY)
        #expect(layout.frame.y >= visible.y)
        #expect(layout.buttons.contains { $0.id == "done" && visible.contains(WhiteboardPoint(x: $0.frame.midX, y: $0.frame.midY)) })
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1440, height: 900, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        let sessionChip = session.chipLayout(panelSize: panel, tools: tools, visible: visible)
        let button = sessionChip.buttons.first { $0.id == "tool:rectangle" }
        guard let button else {
            Issue.record("rectangle tool was not registered")
            return
        }
        #expect(button.frame.maxY <= visible.maxY)
        session.pointerDown(at: WhiteboardPoint(x: button.frame.midX, y: button.frame.midY), panelSize: panel, tools: tools, visible: visible)
        #expect(session.armedToolID == "rectangle")
        let empty = session.policy(at: WhiteboardPoint(x: 40, y: 40), panelSize: panel, tools: tools, visible: visible)
        #expect(empty.ignoresMouseEvents)
        session.disarm()
        #expect(session.armedToolID == nil)
        #expect(session.interaction == .passive)
        #expect(session.policy(at: WhiteboardPoint(x: 40, y: 40), panelSize: panel, tools: tools).ignoresMouseEvents)
    }

    @Test func passiveHighlightNoteAndLabelDoNotCapture() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        var wash = WhiteboardStyle.glassStroke
        wash.fillOpacity = 0.18
        let placedHighlight = session.place(WhiteboardMark(id: "wash", kind: .highlight, displayID: 1, origin: WhiteboardPoint(x: 100, y: 100),
                                            size: WhiteboardSize(width: 80, height: 40), style: wash,
                                            accessibleDescription: "A highlight on the glass"))
        let placedNote = session.place(WhiteboardMark(id: "note", kind: .card, displayID: 1, origin: WhiteboardPoint(x: 300, y: 100),
                                            size: WhiteboardSize(width: 120, height: 80), text: "Note",
                                            accessibleDescription: "A note on the glass"))
        let placedLabel = session.place(WhiteboardMark(id: "word", kind: .label, displayID: 1, origin: WhiteboardPoint(x: 500, y: 120),
                                            text: "Label", accessibleDescription: "Label"))
        #expect(placedHighlight)
        #expect(placedNote)
        #expect(placedLabel)
        let tools = WhiteboardToolRegistry()
        let panel = WhiteboardSize(width: 800, height: 600)
        let inside = session.policy(at: WhiteboardPoint(x: 140, y: 120), panelSize: panel, tools: tools)
        let note = session.policy(at: WhiteboardPoint(x: 340, y: 140), panelSize: panel, tools: tools)
        let word = session.presentedMarks().first { $0.id == "word" }
        let labelPolicy: WhiteboardChromePolicy?
        if let word {
            labelPolicy = session.policy(at: WhiteboardPoint(x: word.bounds.midX, y: word.bounds.midY), panelSize: panel, tools: tools)
        } else {
            labelPolicy = nil
        }
        #expect(inside.ignoresMouseEvents)
        #expect(note.ignoresMouseEvents)
        #expect(labelPolicy?.ignoresMouseEvents == true)
        #expect(session.interaction == .passive)
    }

    @Test func assistantCannotReplaceAnUnlockedUserStroke() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 400, height: 300, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        let stroke = WhiteboardMark(id: "mine", owner: .user, kind: .ink, displayID: 1,
                                    points: [WhiteboardPoint(x: 8, y: 8), WhiteboardPoint(x: 24, y: 16)],
                                    accessibleDescription: "A stroke on the glass")
        let placed = session.place(stroke)
        #expect(placed)
        var attack = stroke
        attack.owner = .assistant
        attack.revision = stroke.revision + 1
        attack.points = [WhiteboardPoint(x: 1, y: 1), WhiteboardPoint(x: 2, y: 2)]
        let result = session.adopt([attack])
        #expect(result.conflicts == ["mine"])
        #expect(session.marks.first { $0.id == "mine" }?.points == stroke.points)
    }

    @Test func scrollZoomUsesOneUndoAndTheHostClockAdvancesOnlyWhilePlaying() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 400, height: 300, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        let anchor = WhiteboardPoint(x: 80, y: 60)
        session.zoom(by: 1.25, around: anchor)
        session.zoom(by: 1.25, around: anchor)
        session.zoom(by: 1.1, around: anchor)
        #expect(session.canUndo)
        session.undo()
        #expect(session.canUndo == false)
        #expect(session.camera.zoom == 1)
        session.advanceClock(byMs: 50)
        #expect(session.playheadMs == 0)
        session.play()
        session.advanceClock(byMs: 50)
        #expect(abs(session.playheadMs - 50) < 0.001)
        session.pause()
        session.advanceClock(byMs: 50)
        #expect(abs(session.playheadMs - 50) < 0.001)
    }

    @Test func emptyGlassMouseDownWhileArmedStaysClickThroughUntilTheStrokeMoves() {
        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 800, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        var tools = WhiteboardToolRegistry()
        WhiteboardHostTools.installReference(into: &tools)
        let panel = WhiteboardSize(width: 800, height: 600)
        func arm(_ id: String) {
            let button = session.chipLayout(panelSize: panel, tools: tools).buttons.first { $0.id == id }
            let hit = WhiteboardPoint(x: button?.frame.midX ?? 0, y: button?.frame.midY ?? 0)
            session.pointerDown(at: hit, panelSize: panel, tools: tools)
            session.pointerUp(at: hit, tools: tools)
        }
        arm("tool:rectangle")
        #expect(session.interaction == .armed)
        let empty = WhiteboardPoint(x: 40, y: 40)
        let before = session.marks.count
        session.pointerDown(at: empty, panelSize: panel, tools: tools)
        #expect(session.interaction == .armed)
        #expect(session.hasLatentEmptyPress)
        #expect(session.draft == nil)
        #expect(session.canUndo == false)
        #expect(session.policy(at: empty, panelSize: panel, tools: tools).ignoresMouseEvents)
        session.pointerUp(at: empty, tools: tools)
        #expect(session.interaction == .armed)
        #expect(session.hasLatentEmptyPress == false)
        #expect(session.marks.count == before)
        #expect(session.canUndo == false)
        #expect(session.policy(at: empty, panelSize: panel, tools: tools).ignoresMouseEvents)

        session.pointerDown(at: empty, panelSize: panel, tools: tools)
        let nudge = WhiteboardPoint(x: empty.x + 2, y: empty.y)
        session.pointerMove(to: nudge, tools: tools)
        #expect(session.interaction == .armed)
        #expect(session.hasLatentEmptyPress)
        #expect(session.policy(at: nudge, panelSize: panel, tools: tools).ignoresMouseEvents)
        let drawn = WhiteboardPoint(x: empty.x + 80, y: empty.y + 50)
        session.pointerMove(to: drawn, tools: tools)
        #expect(session.interaction == .drawing)
        #expect(session.hasLatentEmptyPress == false)
        #expect(session.policy(at: drawn, panelSize: panel, tools: tools).ignoresMouseEvents == false)
        session.pointerUp(at: drawn, tools: tools)
        let clear = WhiteboardPoint(x: 220, y: 80)
        #expect(session.interaction == .armed)
        #expect(session.policy(at: clear, panelSize: panel, tools: tools).ignoresMouseEvents)
        #expect(session.marks.contains { $0.kind == .rectangle })

        arm("tool:text")
        let textAt = WhiteboardPoint(x: 400, y: 400)
        session.pointerDown(at: textAt, panelSize: panel, tools: tools)
        #expect(session.interaction == .armed)
        #expect(session.policy(at: textAt, panelSize: panel, tools: tools).ignoresMouseEvents)
        session.pointerUp(at: textAt, tools: tools)
        #expect(session.interaction == .editingText)
        #expect(session.policy(at: clear, panelSize: panel, tools: tools).ignoresMouseEvents)
    }

    @Test func handDrawnInkProducesDeterministicSmoothCurvesDoublePassAndOpenArrowheads() throws {
        let wing = [
            WhiteboardPoint(x: 100, y: 240),
            WhiteboardPoint(x: 180, y: 190),
            WhiteboardPoint(x: 290, y: 185),
            WhiteboardPoint(x: 380, y: 230),
            WhiteboardPoint(x: 240, y: 245),
            WhiteboardPoint(x: 100, y: 240),
        ]
        let smoothed = WhiteboardHandDrawn.smoothPolyline(wing, samplesPerSegment: 6)
        #expect(smoothed.count > wing.count * 3)
        #expect(smoothed.count <= WhiteboardLimits.points)
        #expect(abs(smoothed[0].x - wing[0].x) < 0.001)
        #expect(abs(smoothed[0].y - wing[0].y) < 0.001)

        let secondA = WhiteboardHandDrawn.secondaryStroke(smoothed, seed: 77, roughness: 0.55, weight: 3.2)
        let secondB = WhiteboardHandDrawn.secondaryStroke(smoothed, seed: 77, roughness: 0.55, weight: 3.2)
        let secondClean = WhiteboardHandDrawn.secondaryStroke(smoothed, seed: 77, roughness: 0, weight: 3.2)
        #expect(secondA == secondB)
        #expect(secondA.count >= 4)
        #expect(secondClean.isEmpty)

        let circleRect = WhiteboardRect(x: 200, y: 150, width: 120, height: 80)
        let sketchyCircle = WhiteboardHandDrawn.sketchyEllipse(in: circleRect, seed: 19, roughness: 0.6, samples: 40)
        #expect(sketchyCircle.count == 41)
        #expect(sketchyCircle == WhiteboardHandDrawn.sketchyEllipse(in: circleRect, seed: 19, roughness: 0.6, samples: 40))
        // Natural closure overshoot keeps the last point slightly displaced from the start.
        let endGap = whiteboardDistance(sketchyCircle[0], sketchyCircle[sketchyCircle.count - 1])
        #expect(endGap > 1.0)

        let tip = WhiteboardPoint(x: 300, y: 200)
        let before = WhiteboardPoint(x: 220, y: 200)
        let head = WhiteboardHandDrawn.openArrowhead(tip: tip, before: before, width: 3.5, seed: 55, roughness: 0.5)
        #expect(head.left.count == 3)
        #expect(head.right.count == 3)
        #expect(head.left[0] == tip)
        #expect(head.right[0] == tip)
        // Both chevron legs sweep back behind the tip (x < tip.x) on opposite sides of the shaft.
        #expect(head.left[2].x < tip.x && head.right[2].x < tip.x)
        #expect((head.left[2].y - tip.y) * (head.right[2].y - tip.y) < 0)

        let box = WhiteboardRect(x: 40, y: 40, width: 140, height: 90)
        let rectHatch = WhiteboardHandDrawn.hachureLines(in: box, kind: .rectangle, seed: 12, spacing: 10, roughness: 0.45)
        let ellipseHatch = WhiteboardHandDrawn.hachureLines(in: box, kind: .ellipse, seed: 12, spacing: 10, roughness: 0.45)
        let diamondHatch = WhiteboardHandDrawn.hachureLines(in: box, kind: .diamond, seed: 12, spacing: 10, roughness: 0.45)
        #expect(!rectHatch.isEmpty)
        #expect(!ellipseHatch.isEmpty)
        #expect(!diamondHatch.isEmpty)
        let padded = box.insetBy(dx: -3, dy: -3)
        for (a, b) in rectHatch + ellipseHatch + diamondHatch {
            #expect(padded.contains(a) && padded.contains(b))
        }
    }

    @Test func connectorsMeetShapeEdgesAndPresentedMarksExposeSecondaryPassAndReveal() throws {
        let display = WhiteboardDisplayFrame(displayID: 5, globalX: 0, globalY: 0, width: 900, height: 600, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("display was rejected")
            return
        }
        let placedA = session.place(WhiteboardMark(
            id: "boxA", kind: .rectangle, displayID: display.displayID,
            origin: WhiteboardPoint(x: 100, y: 200), size: WhiteboardSize(width: 100, height: 60)))
        let placedB = session.place(WhiteboardMark(
            id: "boxB", kind: .rectangle, displayID: display.displayID,
            origin: WhiteboardPoint(x: 400, y: 200), size: WhiteboardSize(width: 100, height: 60)))
        let placedLink = session.place(WhiteboardMark(
            id: "linkAB", kind: .connector, displayID: display.displayID, fromID: "boxA", toID: "boxB"))
        let placedLabel = session.place(WhiteboardMark(
            id: "lblA", kind: .label, displayID: display.displayID,
            origin: WhiteboardPoint(x: 250, y: 150), text: "Flow"))
        #expect(placedA && placedB && placedLink && placedLabel)

        let addedCue = session.addCue(WhiteboardCue(id: "c-lbl", markID: "lblA", atMs: 0, durationMs: 400, kind: .reveal))
        #expect(addedCue)
        session.setPlayhead(ms: 100)
        let midMarks = session.presentedMarks()
        let midLabel = try #require(midMarks.first { $0.id == "lblA" })
        #expect(midLabel.opacity > 0 && midLabel.opacity < 1.0)
        #expect(midLabel.reveal > 0 && midLabel.reveal < 1.0)

        session.setReduceMotion(true)
        let reducedMarks = session.presentedMarks()
        let reducedLabel = try #require(reducedMarks.first { $0.id == "lblA" })
        #expect(abs(reducedLabel.opacity - 1.0) < 0.001)
        #expect(abs(reducedLabel.reveal - 1.0) < 0.001)

        let link = try #require(reducedMarks.first { $0.id == "linkAB" })
        let start = try #require(link.points.first)
        let end = try #require(link.points.last)
        // Edge-to-edge connector starts near boxA's right edge (~204) and ends near boxB's left edge (~396).
        #expect(start.x > 195 && start.x < 220)
        #expect(end.x > 380 && end.x < 405)
        #expect(!link.secondaryPoints.isEmpty)
        #expect(link.roughness > 0)

        // Short local tangent lookback keeps full chevron wing length when shaftLength is provided.
        let shortTangentHead = WhiteboardHandDrawn.openArrowhead(
            tip: WhiteboardPoint(x: 300, y: 200),
            before: WhiteboardPoint(x: 294, y: 200),
            width: 3.5,
            seed: 55,
            roughness: 0.4,
            shaftLength: 120
        )
        #expect(whiteboardDistance(shortTangentHead.left[0], shortTangentHead.left[2]) >= 11.0)
        #expect(whiteboardDistance(shortTangentHead.right[0], shortTangentHead.right[2]) >= 11.0)

        // Degenerate 3-point closed loop [A, B, A] stays finite without spiking.
        let tinyLoop = WhiteboardHandDrawn.smoothPolyline([
            WhiteboardPoint(x: 10, y: 10),
            WhiteboardPoint(x: 50, y: 10),
            WhiteboardPoint(x: 10, y: 10),
        ], samplesPerSegment: 4)
        #expect(tinyLoop.allSatisfy { $0.x >= 5 && $0.x <= 55 && $0.y >= 5 && $0.y <= 15 })

        // Clearing turn scope prunes orphaned cues and hasActiveCues settles after completion.
        session.play()
        session.setReduceMotion(false)
        let turnMark = WhiteboardMark(
            id: "turn1", owner: .assistant, scope: .turn, kind: .line, displayID: display.displayID,
            points: [WhiteboardPoint(x: 20, y: 20), WhiteboardPoint(x: 120, y: 20)])
        let placedTurn = session.place(turnMark)
        let addedTurnCue = session.addCue(WhiteboardCue(id: "c-turn1", markID: "turn1", atMs: 0, durationMs: 300, kind: .reveal))
        #expect(placedTurn && addedTurnCue)
        session.setPlayhead(ms: 150)
        #expect(session.hasActiveCues)
        session.setPlayhead(ms: 500)
        #expect(!session.hasActiveCues)
        _ = session.clear(scope: .turn)
        #expect(!session.cues.contains { $0.markID == "turn1" })
    }
}
