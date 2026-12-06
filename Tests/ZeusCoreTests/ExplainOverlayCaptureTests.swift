import Foundation
import Testing
@testable import ZeusCore

private let explainOverlayCar = "explain how a car can fly"
private let explainOverlayLeaf = "explain how photosynthesis works"

private func explainOverlayDisplay(lines: [ExplainOCRLine], granted: Bool = true, revision: Int = 4,
                                   minX: Double = 0, minY: Double = 0,
                                   width: Double = 1440, height: Double = 900) -> ExplainDisplayReading {
    ExplainDisplayReading(
        displayID: 1, revision: revision,
        displayMinX: minX, displayMinY: minY,
        displayWidth: width, displayHeight: height,
        lines: lines, screenRecordingGranted: granted)
}

private func explainOverlayLine(_ id: String, _ text: String, x: Double, y: Double,
                                width: Double = 80, height: Double = 24) -> ExplainOCRLine {
    ExplainOCRLine(id: id, text: text, minX: x, minY: y, width: width, height: height)
}

private func explainOverlayConsent(setting: Bool = true, asked: Bool = false) -> ExplainDrawOnScreenConsent {
    ExplainDrawOnScreenConsent(settingOn: setting, utteranceAsked: asked)
}

private func explainOverlayRing(_ showcase: ExplainShowcase) -> TalkDraw.Point? {
    if showcase.travels { return showcase.stroke.first }
    for mark in showcase.draw.marks {
        if case .ring(let center, _) = mark.shape { return center }
    }
    return nil
}

@Suite struct ExplainOverlayCaptureTests {

    @Test func aGrantedLineMovesTheSubjectRingOntoThatWord() throws {
        let reading = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: 100, y: 100)])
        let placed = try #require(ExplainOverlayCapture.place(request: explainOverlayCar, reading: reading, consent: explainOverlayConsent()))
        #expect(placed.anchored)
        #expect(placed.targetID == "o1")
        #expect(placed.captureRevision == 4)
        #expect(placed.unanchoredReason == nil)
        let conceptual = try #require(explainOverlayRing(placed.conceptual))
        let moved = try #require(placed.subject)
        #expect(moved != conceptual)
        #expect(explainOverlayRing(placed.shown(at: 4)) == moved)
        let expectedX = 140.0 / 1440.0 * 1280.0
        let expectedY = (900.0 - 112.0) / 900.0 * 720.0
        #expect(abs(moved.x - expectedX) < 0.6)
        #expect(abs(moved.y - expectedY) < 0.6)
        #expect(placed.screenWords == ["car"])
        #expect(placed.showcase.sawSubject)
    }

    @Test func drawConsentOffIgnoresTheReading() throws {
        let reading = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: 100, y: 100)])
        let placed = try #require(ExplainOverlayCapture.place(
            request: explainOverlayCar, reading: reading, consent: explainOverlayConsent(setting: false)))
        #expect(placed.anchored == false)
        #expect(placed.unanchoredReason == ExplainOverlayCapture.drawOff)
        #expect(placed.screenWords.isEmpty)
        #expect(placed.showcase.sawSubject == false)
        #expect(explainOverlayRing(placed.showcase) == explainOverlayRing(placed.conceptual))
        #expect(ExplainOverlayCapture.shouldCapture(consent: explainOverlayConsent(setting: false), screenRecordingGranted: true) == false)
        #expect(ExplainOverlayCapture.words(in: reading, consent: explainOverlayConsent(setting: false)).isEmpty)
    }

    @Test func aSecretLineIsNotADrawTarget() throws {
        let reading = explainOverlayDisplay(lines: [
            explainOverlayLine("o1", "password", x: 40, y: 40),
            explainOverlayLine("o2", "Change password", x: 40, y: 80),
            explainOverlayLine("o3", "api key", x: 40, y: 120),
        ])
        let placed = try #require(ExplainOverlayCapture.place(
            request: "explain how a password works", reading: reading, consent: explainOverlayConsent()))
        #expect(placed.anchored == false)
        #expect(placed.targetID == nil)
        #expect(placed.unanchoredReason == ExplainOverlayCapture.noMatch)
        #expect(placed.screenWords.isEmpty)
        #expect(explainOverlayRing(placed.showcase) == explainOverlayRing(placed.conceptual))
    }

    @Test func aStaleRevisionReturnsTheUnanchoredPlan() throws {
        let reading = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: 100, y: 100)], revision: 7)
        let placed = try #require(ExplainOverlayCapture.place(request: explainOverlayCar, reading: reading, consent: explainOverlayConsent()))
        #expect(placed.anchored)
        let fresh = try #require(explainOverlayRing(placed.shown(at: 7)))
        let stale = try #require(explainOverlayRing(placed.shown(at: 6)))
        #expect(fresh == placed.subject)
        #expect(stale == explainOverlayRing(placed.conceptual))
        #expect(stale != fresh)
    }

    @Test func thePenTravelsFromTheAnchoredWord() throws {
        let reading = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: 100, y: 100)])
        let placed = try #require(ExplainOverlayCapture.place(request: explainOverlayCar, reading: reading, consent: explainOverlayConsent()))
        let opening = try #require(placed.showcase.penFrame(at: 0))
        let finished = try #require(placed.showcase.penFrame(at: ExplainBeatSchedule.gap * 4))
        #expect(opening.bolt != finished.bolt)
        #expect(opening.pointCount < finished.pointCount)
        #expect(placed.showcase.stroke.first == placed.subject)
        #expect(finished.finished)
    }

    @Test func aNegativeDisplayOriginStillLandsOnTheWord() throws {
        // AppKit center (-1035, 475) on a display that starts at x -1440.
        // Canvas center is (360, 340). Forgetting the negative origin would miss it.
        let reading = explainOverlayDisplay(
            lines: [explainOverlayLine("o9", "Photosynthesis", x: -1075, y: 463)],
            minX: -1440, width: 1440, height: 900)
        let placed = try #require(ExplainOverlayCapture.place(request: explainOverlayLeaf, reading: reading, consent: explainOverlayConsent()))
        #expect(placed.anchored)
        #expect(placed.targetID == "o9")
        let moved = try #require(placed.subject)
        let conceptual = try #require(explainOverlayRing(placed.conceptual))
        #expect(moved != conceptual)
        #expect(abs(moved.x - 360) < 0.6)
        #expect(abs(moved.y - 340) < 0.6)
    }

    @Test func aSettingsQuestionStaysUndrawn() {
        #expect(ExplainOverlayCapture.place(request: "draw on screen is on", reading: nil, consent: explainOverlayConsent()) == nil)
        #expect(ExplainOverlayCapture.place(request: "open Safari", reading: nil, consent: explainOverlayConsent()) == nil)
        #expect(ExplainOverlayCapture.askedToDraw("draw on screen is on") == false)
        #expect(ExplainOverlayCapture.askedToDraw("Hey Zeus, draw on my screen how a car can fly"))
        #expect(ExplainOverlayCapture.askedToDraw("annotate how photosynthesis works"))
    }

    @Test func anUngrantedReadingDoesNotMoveTheRing() throws {
        let reading = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: 100, y: 100)], granted: false)
        let placed = try #require(ExplainOverlayCapture.place(request: explainOverlayCar, reading: reading, consent: explainOverlayConsent()))
        #expect(placed.anchored == false)
        #expect(placed.unanchoredReason == ExplainOverlayCapture.recordingOff)
        #expect(placed.screenWords.isEmpty)
        #expect(explainOverlayRing(placed.showcase) == explainOverlayRing(placed.conceptual))
        let broken = explainOverlayDisplay(lines: [explainOverlayLine("o1", "car", x: .nan, y: 10)], revision: -1)
        let refused = try #require(ExplainOverlayCapture.place(request: explainOverlayCar, reading: broken, consent: explainOverlayConsent()))
        #expect(refused.anchored == false)
        #expect(refused.unanchoredReason == ExplainOverlayCapture.unusable)
        #expect(ExplainOverlayCapture.shouldCapture(consent: explainOverlayConsent(), screenRecordingGranted: false) == false)
        #expect(ExplainOverlayCapture.shouldCapture(consent: explainOverlayConsent(setting: false, asked: true), screenRecordingGranted: true))
    }
}
