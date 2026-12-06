import Foundation
import Testing
@testable import ZeusCore

@Suite struct GlassWhiteboardHostTests {
    private let display = GlassWhiteboardDisplay(
        frame: .init(x: 0, y: 0, width: 1440, height: 900),
        menuBarHeight: 24,
        dock: .bottom(height: 80))

    private func draw(_ marks: [TalkDraw.Mark]) -> TalkDraw {
        TalkDraw(screen: 1, marks: marks)
    }

    private func show(_ session: inout GlassWhiteboardSession, token: UUID, marks: [TalkDraw.Mark],
                      revealed: Set<Int>, display: GlassWhiteboardDisplay? = nil,
                      appearance: WindowGlassPalette.Resolved = .dark,
                      reduceTransparency: Bool = false, reduceMotion: Bool = false) -> GlassWhiteboardSession.Update {
        session.show(token: token, draw: draw(marks), revealed: revealed, display: display ?? self.display,
                     appearance: appearance, reduceTransparency: reduceTransparency,
                     reduceMotion: reduceMotion, visibleInShare: false)
    }

    @Test func aGlassBoardSitsInsideTheDisplayAndStaysClickThrough() throws {
        let frame = try #require(GlassWhiteboardHost.layout(
            draw: draw([
                .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
                .init(shape: .card(origin: .init(x: 180, y: 160), text: "Whiteboard"), at: 0),
            ]),
            revealed: [0], display: display, appearance: .dark,
            reduceTransparency: false, reduceMotion: false, visibleInShare: false))
        let chrome = frame.chrome
        #expect(chrome.frame.width == 720 && chrome.frame.height == 480)
        #expect(chrome.frame.x > 24 && chrome.frame.y > 80)
        #expect(chrome.frame.maxX < 1440 - 24 && chrome.frame.maxY < 900 - 24)
        #expect(chrome.frame.contains(chrome.dismiss))
        #expect(display.frame.contains(chrome.frame))
        #expect(chrome.ignoresMouseEvents && !chrome.dismissIgnoresMouseEvents)
        #expect(!chrome.canBecomeKey && !chrome.canBecomeMain)
        #expect(chrome.levelName == "floating")
        #expect(!chrome.visibleInShare)
        #expect(chrome.dismiss.width == 28 && chrome.dismiss.height == 28)
        guard case .glass(let tint, _) = chrome.material else {
            Issue.record("the board is glass")
            return
        }
        #expect(tint.alpha > 0.05 && tint.alpha < 0.45)
        #expect(!chrome.material.isSolid)
    }

    @Test func reduceTransparencyUsesASolidPairThatClearsContrast() throws {
        for appearance: WindowGlassPalette.Resolved in [.dark, .light] {
            let frame = try #require(GlassWhiteboardHost.layout(
                draw: draw([.init(shape: .card(origin: .init(x: 180, y: 160), text: "Notes"), at: 0)]),
                revealed: [0], display: display, appearance: appearance,
                reduceTransparency: true, reduceMotion: true, visibleInShare: false))
            guard case .solid(let fill, let text, _) = frame.chrome.material else {
                Issue.record("Reduce Transparency is a solid slab")
                return
            }
            #expect(fill.alpha == 1 && text.alpha == 1)
            #expect(frame.chrome.ink.red == text.red && frame.chrome.ink.green == text.green && frame.chrome.ink.blue == text.blue)
            #expect(frame.chrome.halo.alpha == 0)
            let ratio = WindowGlassPalette.contrast(text.rgb, fill.rgb)
            #expect(ratio >= GlassWhiteboardHost.minimumSolidContrast)
            let palette = WindowGlassPalette.tokens(appearance)
            #expect(fill.red == palette.window.red && text.red == palette.text.red)
        }
    }

    @Test func reducedMotionSnapsAndAStaleOrDismissedTurnCannotReturn() {
        var session = GlassWhiteboardSession()
        let token = UUID()
        let other = UUID()
        let marks = [TalkDraw.Mark(shape: .card(origin: .init(x: 200, y: 200), text: "Board"), at: 0)]
        #expect(show(&session, token: token, marks: marks, revealed: [0]) == .ignored)
        session.begin(token)
        guard case .shown(let moving) = show(&session, token: token, marks: marks, revealed: [0]) else {
            Issue.record("the turn shows the board")
            return
        }
        #expect(moving.chrome.fadeMilliseconds == GlassWhiteboardHost.fadeMilliseconds)
        guard case .shown(let still) = show(&session, token: token, marks: marks, revealed: [0], reduceMotion: true) else {
            Issue.record("Reduce Motion still shows the board")
            return
        }
        #expect(still.chrome.fadeMilliseconds == 0)
        let before = session.frame
        #expect(show(&session, token: other, marks: marks, revealed: [0]) == .ignored)
        #expect(session.frame == before)
        session.dismiss()
        #expect(session.frame == nil && session.ownerDismissed)
        #expect(show(&session, token: token, marks: marks, revealed: [0]) == .ignored)
        #expect(session.frame == nil)
        session.begin(other)
        guard case .shown = show(&session, token: other, marks: marks, revealed: [0], reduceMotion: true) else {
            Issue.record("a new turn can show the board")
            return
        }
        session.end()
        #expect(session.token == nil && session.frame == nil && !session.ownerDismissed)
    }

    @Test func marksMapIntoTheBoardAndAPointOutsideTheCanvasIsDropped() throws {
        var session = GlassWhiteboardSession()
        let token = UUID()
        session.begin(token)
        let marks = [
            TalkDraw.Mark(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            TalkDraw.Mark(shape: .card(origin: .init(x: 180, y: 160), text: "Inside"), at: 0),
            TalkDraw.Mark(shape: .ring(center: .init(x: 2000, y: 10), radius: 20), at: 0),
            TalkDraw.Mark(shape: .card(origin: .init(x: 400, y: 200), text: "Later"), at: 1),
            TalkDraw.Mark(shape: .ink([.init(x: 10, y: 10), .init(x: 4000, y: 10)]), at: 0),
        ]
        guard case .shown(let frame) = show(&session, token: token, marks: marks, revealed: [0]) else {
            Issue.record("the first beat shows")
            return
        }
        #expect(frame.marks.count == 2)
        #expect(frame.summary == "Inside")
        #expect(frame.marks.allSatisfy { $0.sentence == 0 })
        let card = frame.marks.compactMap { mark -> TalkDraw.Point? in
            if case .card(let origin, _) = mark.kind { return origin }
            return nil
        }
        let origin = try #require(card.first)
        #expect(origin.x != 180 && origin.y != 160)
        #expect(origin.x > 0 && origin.y > 0)
        #expect(origin.x < frame.chrome.frame.width && origin.y < frame.chrome.frame.height)
        guard case .shown(let later) = show(&session, token: token, marks: marks, revealed: [0, 1]) else {
            Issue.record("the next beat adds a card")
            return
        }
        #expect(later.marks.count == 3)
        #expect(later.summary == "Inside. Later")
    }

    @Test func aDisplayThatCannotHoldTheBoardStaysHidden() {
        var session = GlassWhiteboardSession()
        let token = UUID()
        session.begin(token)
        let marks = [TalkDraw.Mark(shape: .card(origin: .init(x: 40, y: 40), text: "Fit"), at: 0)]
        let tiny = GlassWhiteboardDisplay(frame: .init(x: 0, y: 0, width: 200, height: 200), menuBarHeight: 0, dock: nil)
        #expect(show(&session, token: token, marks: marks, revealed: [0], display: tiny) == .hidden)
        #expect(session.frame == nil)
        let broken = GlassWhiteboardDisplay(frame: .init(x: 0, y: 0, width: .nan, height: 900), menuBarHeight: 24, dock: nil)
        #expect(show(&session, token: token, marks: marks, revealed: [0], display: broken) == .hidden)
        let left = GlassWhiteboardDisplay(
            frame: .init(x: -1920, y: 0, width: 1920, height: 1080),
            menuBarHeight: 25,
            dock: .bottom(height: 70))
        guard case .shown(let frame) = show(&session, token: token, marks: marks, revealed: [0], display: left) else {
            Issue.record("a display left of the origin still hosts the board")
            return
        }
        #expect(frame.chrome.frame.x < 0)
        #expect(frame.chrome.frame.maxX <= 0)
        #expect(left.frame.contains(frame.chrome.frame))
    }

    @Test func menuBarAndDockComeFromTheVisibleFrame() {
        let full = GlassWhiteboardRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = GlassWhiteboardRect(x: 0, y: 80, width: 1440, height: 796)
        let read = GlassWhiteboardHost.reading(frame: full, visible: visible)
        #expect(read.menuBarHeight == 24)
        #expect(read.dock == .bottom(height: 80))
        let left = GlassWhiteboardHost.reading(
            frame: full,
            visible: .init(x: 90, y: 0, width: 1350, height: 900))
        #expect(left.menuBarHeight == 0)
        #expect(left.dock == .left(width: 90))
        let outside = GlassWhiteboardHost.reading(
            frame: full,
            visible: .init(x: -10, y: 0, width: 1440, height: 900))
        #expect(outside.frame.width == 0)
        #expect(GlassWhiteboardHost.layout(
            draw: draw([.init(shape: .card(origin: .init(x: 10, y: 10), text: "No"), at: 0)]),
            revealed: [0], display: outside, appearance: .dark,
            reduceTransparency: false, reduceMotion: true, visibleInShare: false) == nil)
    }
}
