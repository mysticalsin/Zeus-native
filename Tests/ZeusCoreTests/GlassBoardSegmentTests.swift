import Foundation
import Testing
@testable import ZeusCore

/// Reduce Motion on the glass board keeps each ink segment on its chord.
/// The bow is a pure function of the endpoints. Nothing here reads a display or a system setting.
@Suite("Glass board segment")
struct GlassBoardSegmentTests {
    private let start = GlassBoardPoint(x: 8, y: 20)
    private let end = GlassBoardPoint(x: 80, y: 20)

    @Test func reducedMotionDrawsTheStraightSegment() {
        let straight = GlassBoardSegment.stroke(from: start, to: end, reduceMotion: true)
        #expect(straight == [start, end])
        #expect(straight.allSatisfy { GlassBoardSegment.chordOffset($0, from: start, to: end) == 0 })
        let control = GlassBoardSegment.control(from: start, to: end, reduceMotion: true)
        #expect(control == GlassBoardPoint(x: 44, y: 20))
        let polyline = [
            GlassBoardPoint(x: 8, y: 20),
            GlassBoardPoint(x: 40, y: 20),
            GlassBoardPoint(x: 80, y: 36),
        ]
        #expect(GlassBoardSegment.stroke(polyline, reduceMotion: true) == polyline)
        let vertical = GlassBoardSegment.stroke(
            from: GlassBoardPoint(x: 12, y: 4),
            to: GlassBoardPoint(x: 12, y: 90),
            reduceMotion: true)
        #expect(vertical.allSatisfy { $0.x == 12 })
    }

    @Test func motionBowsOffTheChordAndStaysStable() {
        let bowed = GlassBoardSegment.stroke(from: start, to: end, reduceMotion: false)
        let again = GlassBoardSegment.stroke(from: start, to: end, reduceMotion: false)
        #expect(bowed == again)
        #expect(bowed.first == start)
        #expect(bowed.last == end)
        #expect(bowed.count == 9)
        let departure = bowed.map { GlassBoardSegment.chordOffset($0, from: start, to: end) }.max() ?? 0
        #expect(departure >= 3)
        let control = GlassBoardSegment.control(from: start, to: end, reduceMotion: false)
        #expect(control != nil)
        #expect(GlassBoardSegment.chordOffset(control!, from: start, to: end) == 6)
        #expect(GlassBoardSegment.control(from: start, to: end, reduceMotion: false) == control)
        let rising = GlassBoardSegment.stroke(
            from: GlassBoardPoint(x: 12, y: 4),
            to: GlassBoardPoint(x: 12, y: 90),
            reduceMotion: false)
        #expect(rising.contains { abs($0.x - 12) >= 3 })
    }

    @Test func aShortOrUnusableSegmentDoesNotInventABow() {
        let near = GlassBoardPoint(x: 4, y: 4)
        let step = GlassBoardPoint(x: 4.4, y: 4)
        let short = GlassBoardSegment.stroke(from: near, to: step, reduceMotion: false)
        #expect(!short.isEmpty)
        #expect(short.allSatisfy { GlassBoardSegment.chordOffset($0, from: near, to: step) < 0.000_001 })
        #expect(GlassBoardSegment.stroke(from: near, to: near, reduceMotion: true).isEmpty)
        #expect(GlassBoardSegment.stroke(from: near, to: near, reduceMotion: false).isEmpty)
        let missing = GlassBoardPoint(x: .nan, y: 1)
        #expect(GlassBoardSegment.stroke(from: missing, to: end, reduceMotion: true).isEmpty)
        #expect(GlassBoardSegment.stroke(from: start, to: GlassBoardPoint(x: 1, y: .infinity), reduceMotion: false).isEmpty)
        #expect(GlassBoardSegment.control(from: start, to: missing, reduceMotion: true) == nil)
        let dropped = GlassBoardSegment.stroke([near, near, end], reduceMotion: true)
        #expect(dropped == [near, end])
        #expect(GlassBoardSegment.stroke([start], reduceMotion: false).isEmpty)
    }
}
