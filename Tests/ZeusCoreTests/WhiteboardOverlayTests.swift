import Foundation
import Testing
@testable import ZeusCore

@Suite struct WhiteboardOverlayTests {
    @Test func glassBoardHasNoFillAndEmptySpacePassesClicks() {
        let report = WhiteboardOverlayHarness.run()
        #expect(report.opened)
        #expect(report.boardFillOpacity == 0)
        #expect(report.chipFillOpacity < 0.5)
        #expect(WhiteboardChromePolicy.panelIsOpaque == false)
        #expect(WhiteboardChromePolicy.canBecomeMain == false)
        #expect(report.passiveEmptyGlassPassesThrough)
        #expect(report.inkHitCaptures)
        #expect(report.selectEmptyGlassPassesThrough)
        #expect(report.armedRectangleCaptures)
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
        #expect(report.explanationKinds.contains("roundedRectangle"))
        #expect(report.explanationKinds.contains("path"))
        #expect(report.explanationKinds.contains("arrow"))
        #expect(report.explanationKinds.contains("label"))
        #expect(report.explanationKinds.contains("card"))
        #expect(report.explanationKinds.contains("ring"))
        #expect(report.explanationKinds.contains("highlight"))
        #expect(report.persisted)
        #expect(report.clearedTurnKeepsPersistent)
        #expect(report.userEditWins)
        #expect(report.connectorFallsBack)
        #expect(report.zoomHoldsAnchor)
        #expect(report.negativeOriginRoundTrip)
        #expect(report.sketchStable)
        #expect(report.reducedMotionSnaps)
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
}
