import Foundation
import Testing
@testable import ZeusCore

struct ClockDrawTests {
    private func cards(_ plan: ClockDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    private func at(hour: Int, minute: Int, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: hour, minute: minute))!
    }

    @Test func theClockDrawsTheDigitsThenTheHalf() {
        let plan = ClockDraw.plan(time: "2:47", period: "PM")
        #expect(plan.map(cards) == ["Clock", "2:47", "PM"])
        #expect(ClockAsk.line(time: "2:47", period: "PM") == "It's 2:47 PM.")
        #expect(plan?.boltCaption(at: 0) == "Clock")
        #expect(plan?.boltCaption(at: ExplainBeatSchedule.gap) == "2:47")
        #expect(plan?.boltCaption(at: ExplainBeatSchedule.gap * 2) == "PM")
        #expect(plan?.guideBolt(at: ExplainBeatSchedule.gap * 2) == TalkDraw.Point(x: 920, y: 250))
        #expect(ClockDraw.plan(time: " ", period: "PM") == nil)
        #expect(ClockDraw.plan(time: "2:47", period: "Noon") == nil)
        #expect(ClockDraw.plan(time: "25:00", period: "PM") == nil)
        let zone = TimeZone(identifier: "America/Sao_Paulo")!
        let afternoon = ClockAsk.parts(now: at(hour: 14, minute: 47, timeZone: zone), timeZone: zone)
        #expect(afternoon.time == "2:47")
        #expect(afternoon.period == "PM")
        #expect(ClockAsk.line(time: afternoon.time, period: afternoon.period) == "It's 2:47 PM.")
        let midnight = ClockAsk.parts(now: at(hour: 0, minute: 0, timeZone: zone), timeZone: zone)
        #expect(midnight.time == "12:00")
        #expect(midnight.period == "AM")
        let noon = ClockAsk.parts(now: at(hour: 12, minute: 1, timeZone: zone), timeZone: zone)
        #expect(noon.time == "12:01")
        #expect(noon.period == "PM")
    }

    @Test func theOverlayClockDrawsBoundedF21Primitives() throws {
        let plan = try #require(ClockDraw.plan(time: "2:47", period: "PM"))
        #expect(plan.primitives.count == OverlayClockPrimitives.maxCount)
        #expect(plan.primitives.map(\.shape) == [.box, .cylinder, .sphere, .cone])
        let atStart = plan.primitiveMarks(at: 0)
        #expect(atStart.map(\.shape) == [.box, .cylinder])
        #expect(atStart.allSatisfy { $0.flatFallback == false && $0.points.count >= 3 && $0.shade != nil })
        #expect(plan.primitiveMarks(at: ExplainBeatSchedule.gap).map(\.shape) == [.box, .sphere, .cylinder])
        let shown = plan.primitiveMarks(at: ExplainBeatSchedule.gap * 2)
        #expect(shown.map(\.shape) == [.box, .cone, .sphere, .cylinder])
        #expect(shown.allSatisfy { $0.clickThrough && $0.performsAction == false })
        for mark in shown where mark.flatFallback == false {
            #expect(span(mark.points) <= OverlayClockPrimitives.maxSpan + 0.001)
            #expect(mark.points.allSatisfy { $0.x > 120 && $0.x < 520 && $0.y > 120 && $0.y < 520 })
            #expect(mark.shade == OverlayClockPrimitives.shade(metalness: plan.primitives.first { $0.id == mark.id }?.metalness))
        }
        let noon = try #require(ClockDraw.plan(time: "2:00", period: "PM"))
        let laterHand = try #require(shown.first { $0.id == "clock-hand" })
        let earlyHand = try #require(noon.primitiveMarks(forBeat: 2).first { $0.id == "clock-hand" })
        #expect(laterHand.points != earlyHand.points)
        let still = plan.primitiveMarks(at: ExplainBeatSchedule.gap * 2)
        #expect(still == shown)

        let huge = OverlayClockPrimitive(id: "huge", shape: .box, beat: 0, yaw: 0.4, metalness: nil,
                                        position: .zero, width: 40, height: 40, depth: 40)
        let clamped = OverlayClockPrimitives.draw([huge], revealedBeats: [0], anchor: .init(x: 320, y: 320))
        #expect(clamped.count == 1)
        #expect(clamped[0].flatFallback == false)
        #expect(span(clamped[0].points) <= OverlayClockPrimitives.maxSpan + 0.001)

        let behind = OverlayClockPrimitive(id: "behind", shape: .cone, beat: 0, yaw: 0, metalness: 0.2,
                                          position: .init(x: 0, y: 0, z: 30), width: 0.2, height: 0.3, depth: 0.2)
        let missed = OverlayClockPrimitives.draw([behind], revealedBeats: [0], anchor: .init(x: 320, y: 320))
        #expect(missed.count == 1)
        #expect(missed[0].flatFallback)
        #expect(missed[0].shade == nil)
        #expect(missed[0].points.count < 3)
        #expect(missed[0].accessibleDescription.contains("Flat fallback"))
        #expect(missed[0].performsAction == false)

        let broken = OverlayClockPrimitive(id: "broken", shape: .sphere, beat: 0, yaw: .nan, metalness: 0,
                                          position: .zero, width: 0.2, height: 0.2, depth: 0.2)
        #expect(OverlayClockPrimitives.draw([broken], revealedBeats: [0], anchor: .init(x: 320, y: 320))[0].flatFallback)

        var crowded = plan.primitives
        crowded.append(.init(id: "extra", shape: .box, beat: 0, yaw: 0, metalness: 0,
                             position: .zero, width: 0.2, height: 0.2, depth: 0.2))
        let capped = OverlayClockPrimitives.draw(crowded, revealedBeats: [0, 1, 2], anchor: .init(x: 320, y: 320))
        #expect(capped.count == OverlayClockPrimitives.maxCount)
        #expect(capped.contains { $0.id == "extra" } == false)

        let drawn = plan.drawnPrimitives(forBeat: 0, pixelWidth: 1280, pixelHeight: 720)
        #expect(drawn.allSatisfy { $0.kind == .path && $0.points.count >= 3 })
        let half = plan.drawnPrimitives(forBeat: 0, pixelWidth: 640, pixelHeight: 360)
        let fullFace = try #require(drawn.first { $0.id == "clock-face" }?.points.first)
        let halfFace = try #require(half.first { $0.id == "clock-face" }?.points.first)
        #expect(abs(halfFace.x - fullFace.x / 2) < 0.001)
        #expect(abs(halfFace.y - fullFace.y / 2) < 0.001)
        let label = OverlayClockPrimitives.drawn(missed, pixelWidth: 1280, pixelHeight: 720,
                                                 canvasWidth: 1280, canvasHeight: 720)
        #expect(label.count == 1)
        #expect(label[0].kind == .label)
        #expect(label[0].text == "cone")
        #expect(label[0].points.count == 1)
    }

    private func span(_ points: [OverlayClockPoint]) -> Double {
        guard let first = points.first else { return 0 }
        let minX = points.reduce(first.x) { min($0, $1.x) }
        let maxX = points.reduce(first.x) { max($0, $1.x) }
        let minY = points.reduce(first.y) { min($0, $1.y) }
        let maxY = points.reduce(first.y) { max($0, $1.y) }
        return max(maxX - minX, maxY - minY)
    }

    @Test func aMeetingTimeIsNotTheWallClock() {
        #expect(ClockAsk.matches("what time is it"))
        #expect(ClockAsk.matches("Hey Zeus, what's the time?"))
        #expect(ClockAsk.matches("current time"))
        #expect(ClockAsk.matches("tell me the time"))
        #expect(!ClockAsk.matches("what time is the meeting"))
        #expect(!ClockAsk.matches("what's next"))
        #expect(!ClockAsk.matches("what's the weather"))
        #expect(!ClockAsk.matches("join my next meeting"))
        #expect(!ClockAsk.matches("new reminder: pay rent"))
    }
}
