import Foundation
import Testing
@testable import ZeusCore

@Suite struct FinishedTaskCardClearTests {
    @Test func aDismissClearsTheCardAndTheOldClockDoesNotFoldTheNextOne() {
        var clock = FinishedTaskCardClock()
        let first = clock.showCard(sessionID: "claude")
        #expect(first.rowLine == FinishedTaskCardClear.rowLine)
        #expect(first.seconds == 3)
        #expect(first.seconds == FinishedTaskCardClear.seconds)
        #expect(first.sessionID == "claude")
        #expect(clock.cardShown)

        let closed = clock.dismiss()
        #expect(closed == .clearCard)
        #expect(!clock.cardShown)
        #expect(clock.fold(armed: first, approvalUp: false, peeking: true, cardSession: nil) == .hold)
        #expect(clock.dismiss() == .hold)

        let next = clock.showCard(sessionID: "claude")
        #expect(next.generation != first.generation)
        #expect(clock.fold(armed: first, approvalUp: false, peeking: true, cardSession: "claude") == .hold)
        #expect(clock.fold(armed: next, approvalUp: false, peeking: true, cardSession: "claude") == .clearCard)
        #expect(clock.fold(armed: next, approvalUp: false, peeking: true, cardSession: "other") == .hold)
    }

    @Test func aLaterAgentPeekKeepsTheIslandAndTheRowStaysFinished() {
        var clock = FinishedTaskCardClock()
        let card = clock.showCard(sessionID: "research")
        #expect(card.rowLine == "Finished")
        clock.replace()
        #expect(!clock.cardShown)
        #expect(clock.fold(armed: card, approvalUp: false, peeking: true, cardSession: "research") == .hold)

        let status = clock.showStatusPeek()
        #expect(status.sessionID == nil)
        #expect(status.rowLine == FinishedTaskCardClear.rowLine)
        #expect(clock.fold(armed: status, approvalUp: false, peeking: true, cardSession: nil) == .foldPeekOnly)
        clock.replace()
        #expect(clock.fold(armed: status, approvalUp: false, peeking: true, cardSession: nil) == .hold)
    }

    @Test func anApprovalOrAClosedNotchHoldsTheFold() {
        var clock = FinishedTaskCardClock()
        let card = clock.showCard(sessionID: "claude")
        #expect(clock.fold(armed: card, approvalUp: true, peeking: true, cardSession: "claude") == .hold)
        #expect(clock.fold(armed: card, approvalUp: false, peeking: false, cardSession: "claude") == .hold)
        #expect(FinishedTaskCardClear.statusPeekMayFold(cardShown: true, approvalUp: false, peeking: true) == false)
        #expect(FinishedTaskCardClear.statusPeekMayFold(cardShown: false, approvalUp: true, peeking: true) == false)
        #expect(FinishedTaskCardClear.statusPeekMayFold(cardShown: false, approvalUp: false, peeking: false) == false)
        #expect(FinishedTaskCardClear.statusPeekMayFold(cardShown: false, approvalUp: false, peeking: true))
        clock.noteCardCleared()
        #expect(!clock.cardShown)
        #expect(clock.fold(armed: card, approvalUp: false, peeking: true, cardSession: nil) == .hold)
    }

    @Test func reduceMotionRemovesTheCardInPlace() {
        #expect(FinishedTaskCardClear.travelsOnDismiss(reduceMotion: true) == false)
        #expect(FinishedTaskCardClear.travelsOnDismiss(reduceMotion: false))
    }
}
