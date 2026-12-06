import Foundation

/// Dismiss and clear for the finished-agent task card.
///
/// The peek card keeps the summary. The session row keeps a short line, so that
/// paragraph does not stay in the agents list after the card leaves.
/// The three-second fold belongs to one generation. A later card, a dismissed card,
/// an approval, or a peek that is no longer this card stays up.
public enum FinishedTaskCardClear {
    public static let seconds: TimeInterval = 3
    /// The agents-list line after the summary has moved onto the card, or after the card leaves.
    public static let rowLine = "Finished"

    public struct Step: Equatable, Sendable {
        public var generation: Int
        /// Set when this clock armed the card. Nil is a Done peek with no card.
        public var sessionID: String?
        public var rowLine: String
        public var seconds: TimeInterval

        public init(generation: Int, sessionID: String?, rowLine: String, seconds: TimeInterval) {
            self.generation = generation
            self.sessionID = sessionID
            self.rowLine = rowLine
            self.seconds = seconds
        }
    }

    public enum Fold: Equatable, Sendable {
        /// Leave the island alone.
        case hold
        /// Clear the finished card, keep the short row, and fold the peek.
        case clearCard
        /// Fold a Done peek that never showed the card.
        case foldPeekOnly
    }

    /// Reduce Motion removes the card in place. Otherwise it may travel a few points.
    public static func travelsOnDismiss(reduceMotion: Bool) -> Bool { !reduceMotion }

    /// A notification peek must not fold the island out from under the finished task card.
    public static func statusPeekMayFold(cardShown: Bool, approvalUp: Bool, peeking: Bool) -> Bool {
        peeking && !approvalUp && !cardShown
    }
}

/// One finished-task clock. A new card or a new agent peek advances the generation,
/// so an older three-second wait cannot clear the island that replaced it.
public struct FinishedTaskCardClock: Equatable, Sendable {
    public private(set) var generation = 0
    public private(set) var sessionID: String?
    public private(set) var cardShown = false

    public init() {}

    public mutating func showCard(sessionID: String) -> FinishedTaskCardClear.Step {
        generation += 1
        self.sessionID = sessionID
        cardShown = true
        return step(sessionID: sessionID)
    }

    /// The task finished with no card. The Done peek still folds on this clock.
    public mutating func showStatusPeek() -> FinishedTaskCardClear.Step {
        generation += 1
        sessionID = nil
        cardShown = false
        return step(sessionID: nil)
    }

    /// A new agent peek. The previous card's clock no longer owns the island.
    public mutating func replace() {
        generation += 1
        sessionID = nil
        cardShown = false
    }

    /// The close button, Escape, or Open. A card that is already gone does nothing.
    public mutating func dismiss() -> FinishedTaskCardClear.Fold {
        guard cardShown, generation > 0 else { return .hold }
        cardShown = false
        sessionID = nil
        return .clearCard
    }

    /// The card left because the peek folded. A late notification must not treat it as still up.
    public mutating func noteCardCleared() {
        cardShown = false
        sessionID = nil
    }

    public func fold(armed: FinishedTaskCardClear.Step, approvalUp: Bool, peeking: Bool, cardSession: String?) -> FinishedTaskCardClear.Fold {
        guard peeking, !approvalUp, armed.generation == generation, armed.generation > 0 else { return .hold }
        if let session = armed.sessionID {
            guard cardShown, sessionID == session, cardSession == session else { return .hold }
            return .clearCard
        }
        guard !cardShown else { return .hold }
        return .foldPeekOnly
    }

    private func step(sessionID: String?) -> FinishedTaskCardClear.Step {
        FinishedTaskCardClear.Step(generation: generation, sessionID: sessionID,
                                   rowLine: FinishedTaskCardClear.rowLine, seconds: FinishedTaskCardClear.seconds)
    }
}
