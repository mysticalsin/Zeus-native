import Foundation

/// The speculative-brain pause. A partial whose phrase key has not changed must not buy another
/// `pauseMs` of waiting. The caller passes the same key `AheadBrain` will compare later.
public enum PartialPause {
    public static let pauseMs = 700

    public enum Effect: Equatable, Sendable {
        /// Nothing is armed, and this partial is empty.
        case idle
        /// The clock already running is for this same phrase.
        case keep
        /// The phrase changed. The previous wait is void and a new one starts now.
        case restart
        /// The phrase went away. Drop the wait.
        case cancel
    }

    public struct Clock: Equatable, Sendable {
        public private(set) var key = ""
        public private(set) var restarts = 0
        private var running = false

        public init() {}

        public mutating func note(_ key: String) -> Effect {
            if key.isEmpty {
                let wasRunning = running
                self.key = ""
                running = false
                return wasRunning ? .cancel : .idle
            }
            if running, key == self.key { return .keep }
            self.key = key
            running = true
            restarts += 1
            return .restart
        }

        public mutating func stop() {
            key = ""
            running = false
        }
    }
}
