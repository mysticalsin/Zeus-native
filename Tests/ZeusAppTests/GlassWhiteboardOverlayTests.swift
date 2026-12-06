import AppKit
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Own-process panels only. Nothing is captured, and the board never takes the pointer
/// except its close control. The display is injected, so the check does not need a screen.
@MainActor
@Suite("Glass whiteboard overlay", .serialized)
struct GlassWhiteboardOverlayTests {
    private func host(reduceTransparency: Bool = false, reduceMotion: Bool = true) -> GlassWhiteboardOverlayHost {
        GlassWhiteboardOverlayHost(
            display: {
                GlassWhiteboardDisplay(
                    frame: .init(x: -1920, y: 0, width: 1920, height: 1080),
                    menuBarHeight: 25,
                    dock: .bottom(height: 70))
            },
            appearance: { .dark },
            reduceTransparency: { reduceTransparency },
            reduceMotion: { reduceMotion })
    }

    private func draw() -> TalkDraw {
        TalkDraw(screen: 1, marks: [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .arrow(from: .init(x: 200, y: 200), to: .init(x: 480, y: 360)), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Whiteboard"), at: 0),
        ])
    }

    @Test func theBoardIsClickThroughAndTheCloseControlIsTheOnlyHitTarget() throws {
        let overlay = host()
        defer { overlay.end() }
        let token = UUID()
        overlay.begin(token)
        #expect(overlay.show(token: token, draw: draw(), revealed: [0]))
        #expect(overlay.isVisible)
        #expect(overlay.ownedWindows.count == 2)
        let board = try #require(overlay.ownedWindows.first { $0.ignoresMouseEvents })
        let close = try #require(overlay.ownedWindows.first { !$0.ignoresMouseEvents })
        #expect(!board.canBecomeKey && !board.canBecomeMain)
        #expect(!close.canBecomeKey && !close.canBecomeMain)
        #expect(board.styleMask.contains(.nonactivatingPanel))
        #expect(close.styleMask.contains(.nonactivatingPanel))
        #expect(board.sharingType == .none && close.sharingType == .none)
        #expect(board.frame.width == 720 && board.frame.height == 480)
        #expect(board.frame.origin.x < 0 && board.frame.maxX <= 0)
        #expect(abs(close.frame.width - 28) < 0.5 && abs(close.frame.height - 28) < 0.5)
        #expect(board.frame.contains(close.frame))
        #expect(overlay.showsBlur)
        #expect(board.alphaValue == 1)
        #expect(!overlay.playedFade)
        let button = try #require(close.contentView as? NSButton)
        #expect(button.accessibilityLabel() == "Close glass whiteboard")
    }

    @Test func aDismissedBoardStaysHiddenUntilTheNextTurn() throws {
        let overlay = host()
        defer { overlay.end() }
        let token = UUID()
        let later = UUID()
        overlay.begin(token)
        #expect(overlay.show(token: token, draw: draw(), revealed: [0]))
        let board = try #require(overlay.ownedWindows.first { $0.ignoresMouseEvents })
        #expect(!overlay.show(token: later, draw: draw(), revealed: [0]))
        #expect(overlay.ownedWindows.first { $0.ignoresMouseEvents } === board)
        let close = try #require(overlay.ownedWindows.first { !$0.ignoresMouseEvents })
        let button = try #require(close.contentView as? NSButton)
        button.performClick(nil)
        #expect(!overlay.isVisible && overlay.ownedWindows.isEmpty)
        #expect(overlay.show(token: token, draw: draw(), revealed: [0]) == false)
        #expect(overlay.ownedWindows.isEmpty)
        overlay.begin(later)
        #expect(overlay.show(token: later, draw: draw(), revealed: [0]))
        #expect(overlay.isVisible)
        overlay.end()
        #expect(!overlay.isVisible && overlay.ownedWindows.isEmpty && board.contentView == nil)
    }

    @Test func reduceTransparencyShowsNoBlurAndHideLeavesNoPanel() {
        let overlay = host(reduceTransparency: true, reduceMotion: false)
        defer { overlay.end() }
        let token = UUID()
        overlay.begin(token)
        #expect(overlay.show(token: token, draw: draw(), revealed: [0]))
        #expect(overlay.playedFade)
        #expect(!overlay.showsBlur)
        let board = overlay.ownedWindows.first { $0.ignoresMouseEvents }
        #expect(board?.isOpaque == true)
        #expect(overlay.lastFrame?.chrome.material.isSolid == true)
        #expect(overlay.lastFrame?.chrome.fadeMilliseconds == GlassWhiteboardHost.fadeMilliseconds)
        overlay.end()
        #expect(overlay.ownedWindows.isEmpty && !overlay.isVisible)
    }
}
