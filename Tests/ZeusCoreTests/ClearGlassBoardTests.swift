import Foundation
import Testing
@testable import ZeusCore

@Suite struct ClearGlassBoardTests {
    private func display() -> ClearGlassDisplay {
        ClearGlassDisplay(width: 1440, height: 900, visibleX: 0, visibleY: 25,
                          visibleWidth: 1440, visibleHeight: 820, minX: 0, minY: 0)
    }

    @Test func explainHowBreadRisesLandsOnClearGlassBesideALockedSticky() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        var board = ClearGlassBoard()
        let first = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 10_000)
        #expect(first)
        let sticky = ClearGlassPoint(x: board.slab.x + 40, y: board.slab.y + 40)
        let locked = board.lockUserSticky(id: "yeast", text: "Yeast", at: sticky)
        #expect(locked)
        let kept = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 10_000)
        #expect(kept)
        let shown = board.presentedMarks()
        let slab = board.slab
        let kinds = Set(shown.map(\.kind))
        #expect(kinds.isSuperset(of: [.ring, .arrow, .ink, .card]))
        #expect(shown.contains { $0.id == "yeast" && $0.owner == .user && $0.text == "Yeast" })
        #expect(shown.allSatisfy { $0.performsAction == false })
        #expect(board.fillOpacity == 0)
        #expect(shown.allSatisfy { slab.contains($0.points[0]) })
        let outside = TalkDraw(screen: 1, marks: [
            TalkDraw.Mark(shape: .ring(center: TalkDraw.Point(x: 1400, y: 10), radius: 12), at: 0),
        ])
        var dropped = ClearGlassBoard()
        let droppedDraw = dropped.adoptDraw(outside, token: "turn-b", display: display(), playheadMs: 0)
        #expect(droppedDraw)
        #expect(dropped.presentedMarks().isEmpty)
    }

    @Test func aFutureCueStaysOffTheGlassUntilItsSample() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        var board = ClearGlassBoard()
        let atStart = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 0)
        #expect(atStart)
        let early = board.presentedMarks().filter { $0.owner == .assistant }
        #expect(early.allSatisfy { $0.dueMs == 0 })
        #expect(!early.contains { $0.kind == .arrow || $0.kind == .ink })
        let atMiddle = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 500)
        #expect(atMiddle)
        let mid = board.presentedMarks()
        #expect(mid.contains { $0.kind == .arrow })
        #expect(!mid.contains { $0.kind == .card && $0.owner == .assistant && $0.dueMs >= 1000 })
        let atEnd = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 1000)
        #expect(atEnd)
        #expect(board.presentedMarks().contains { $0.kind == .card && $0.owner == .assistant && $0.dueMs == 1000 })
    }

    @Test func emptyGlassStaysClickThroughUntilThePointerTravels() throws {
        var board = ClearGlassBoard()
        let slab = ClearGlassBoard.slab(on: display())
        let drawn = board.adoptDraw(TalkDraw(screen: 1, marks: [
            TalkDraw.Mark(shape: .ink([TalkDraw.Point(x: 200, y: 200), TalkDraw.Point(x: 420, y: 260)]), at: 0),
            TalkDraw.Mark(shape: .ring(center: TalkDraw.Point(x: 300, y: 180), radius: 20), at: 0),
        ]), token: "turn-a", display: display(), playheadMs: 0)
        #expect(drawn)
        let glass = ClearGlassPoint(x: slab.x + 12, y: slab.y + 12)
        board.arm(.pen)
        #expect(board.pointer.ignoresMouse)
        board.pointerDown(at: glass)
        #expect(board.pointer.strokeOpen == false)
        #expect(board.pointer.ignoresMouse)
        board.pointerMove(to: ClearGlassPoint(x: glass.x + 3, y: glass.y))
        board.pointerUp()
        #expect(board.pointer.armed)
        #expect(board.pointer.strokeOpen == false)
        #expect(board.pointer.ignoresMouse)
        board.pointerDown(at: glass)
        board.pointerMove(to: ClearGlassPoint(x: glass.x + 4, y: glass.y))
        #expect(board.pointer.strokeOpen)
        #expect(board.pointer.ignoresMouse == false)
        board.arm(.text)
        board.pointerDown(at: ClearGlassPoint(x: slab.x + 30, y: slab.y + 30))
        board.pointerUp(text: "Proof")
        #expect(board.pointer.placedText == "Proof")
        #expect(board.pointer.strokeOpen == false)
        board.arm(.select)
        let ink = try #require(board.marks.first { $0.kind == .ink })
        board.pointerDown(at: ink.points[0])
        #expect(board.pointer.hitID == ink.id)
        #expect(board.pointer.ignoresMouse == false)
        let ring = try #require(board.marks.first { $0.kind == .ring })
        board.pointerDown(at: ring.points[0])
        #expect(board.pointer.hitID == nil)
        #expect(board.pointer.ignoresMouse)
    }

    @Test func aFullCanvasFillIsRefusedAndTheBufferStaysClear() {
        var board = ClearGlassBoard()
        let drawn = board.adoptDraw(TalkDraw(screen: 1, marks: [
            TalkDraw.Mark(shape: .card(origin: TalkDraw.Point(x: 180, y: 160), text: "Question"), at: 0),
        ]), token: "turn-a", display: display(), playheadMs: 0)
        #expect(drawn)
        let before = board.marks
        let slab = board.slab
        #expect(board.refusesFill(slab))
        #expect(board.fillOpacity == 0)
        #expect(board.marks == before)
        board.eraseMarks()
        #expect(board.marks.isEmpty)
        #expect(board.fillOpacity == 0)
        let urlNote = board.lockUserSticky(id: "note", text: " https://secret.example/note ", at: ClearGlassPoint(x: slab.x + 8, y: slab.y + 8))
        #expect(urlNote == false)
        #expect(board.marks.isEmpty)
    }

    @Test func aWireOwnerUserDoesNotMintAUserMark() {
        let slab = ClearGlassBoard.slab(on: display())
        let user = VoiceVisualObject(id: "freehand", revision: 1, owner: .user, scope: .turn, kind: .path,
                                     points: [VoiceVisualPoint(u: 0.2, v: 0.2), VoiceVisualPoint(u: 0.4, v: 0.3)],
                                     accessibleDescription: "Ink")
        #expect(ClearGlassBoard.markFromWire(user, sentence: 0, index: 0, slab: slab, playheadMs: 0) == nil)
        let assistant = VoiceVisualObject(id: "ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring,
                                          accessibleDescription: "Ring")
        let mark = ClearGlassBoard.markFromWire(assistant, sentence: 0, index: 0, slab: slab, playheadMs: 0)
        #expect(mark?.owner == .assistant)
        #expect(mark?.kind == .ring)
        #expect(mark?.performsAction == false)
    }

    @Test func theOwnerCloseHidesTheSameTurnUntilANewToken() throws {
        let turn = try #require(VoiceVisualExplainRouter.plan(utterance: "explain how bread rises"))
        var board = ClearGlassBoard()
        let opened = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 10_000)
        #expect(opened)
        #expect(!board.presentedMarks().isEmpty)
        board.closeByOwner()
        #expect(board.presentedMarks().isEmpty)
        let sameTurn = board.adoptTurn(turn, token: "turn-a", display: display(), playheadMs: 10_000)
        #expect(sameTurn == false)
        #expect(board.presentedMarks().isEmpty)
        let nextTurn = board.adoptTurn(turn, token: "turn-b", display: display(), playheadMs: 10_000)
        #expect(nextTurn)
        #expect(board.presentedMarks().contains { $0.owner == .assistant })
    }
}
