import Foundation

/// Ensures tool actions never commit from a partial that later changes (O2).
public enum PartialActionAnswer: Equatable, Sendable {
    case act
    case refuse
}

public struct PartialActionGate: Sendable, Equatable {
    public private(set) var lastPartialKey: String?
    public private(set) var committedPartialKey: String?
    /// The raw partial whose key is already in `lastPartialKey`. Arm and fire of that same
    /// text do not scan it again.
    private var armedText: String?

    public init() {}

    public static func == (lhs: PartialActionGate, rhs: PartialActionGate) -> Bool {
        lhs.lastPartialKey == rhs.lastPartialKey && lhs.committedPartialKey == rhs.committedPartialKey
    }

    public mutating func observePartial(_ text: String) {
        if text == armedText, lastPartialKey != nil { return }
        armedText = text
        lastPartialKey = Self.key(text)
    }

    /// Call when a fast path or tool would act on the current partial.
    /// `.act` records the commit. `.refuse` leaves the commit untouched: nothing was observed,
    /// or a later partial replaced this one.
    public mutating func answer(_ text: String) -> PartialActionAnswer {
        let key = Self.key(text)
        guard key == lastPartialKey else { return .refuse }
        committedPartialKey = key
        return .act
    }

    /// Call when a fast path or tool would act on the current partial. Returns false if the partial
    /// was superseded before the final transcript landed.
    public mutating func mayActOnPartial(_ text: String) -> Bool {
        if text == armedText, let lastPartialKey {
            committedPartialKey = lastPartialKey
            return true
        }
        return answer(text) == .act
    }

    public mutating func finalize(_ text: String) {
        let key = Self.key(text)
        if committedPartialKey != nil, committedPartialKey != key {
            committedPartialKey = nil
        }
        lastPartialKey = key
        armedText = text
    }

    /// Lowercased text with each whitespace run collapsed to one space, ends trimmed.
    /// ASCII, which is the live partial, stays on a byte scan. Other text uses the same
    /// whitespace class as a `\s+` expression, without compiling one per partial.
    /// A zero-width space stays. The blank check is read from `PartialActionGateBox`.
    public static func key(_ text: String) -> String {
        if let ascii = asciiKey(text) { return ascii }
        let lowered = text.lowercased()
        var out = ""
        out.reserveCapacity(lowered.utf8.count)
        var pendingSpace = false
        var started = false
        for scalar in lowered.unicodeScalars {
            if scalar.properties.isWhitespace {
                if started { pendingSpace = true }
                continue
            }
            if pendingSpace {
                out.append(" ")
                pendingSpace = false
            }
            started = true
            out.unicodeScalars.append(scalar)
        }
        return PartialActionGateBox.trimmedKey(out)
    }

    /// A-Z fold and ASCII whitespace only. Nil when any byte is outside ASCII, so the Unicode
    /// path keeps the same result as `\s`. Every ASCII member of `PartialActionGateBox.blankScalars`
    /// (0x09...0x0D and 0x20) is skipped at both ends, so the result is already trimmed.
    private static func asciiKey(_ text: String) -> String? {
        let utf8 = text.utf8
        let count = utf8.count
        if count == 0 { return "" }
        if let fast = utf8.withContiguousStorageIfAvailable({ src -> String? in
            guard let base = src.baseAddress else { return "" }
            for index in 0..<src.count where base[index] >= 128 {
                return nil
            }
            let result = String(unsafeUninitializedCapacity: src.count) { dst in
                guard let out = dst.baseAddress else { return 0 }
                var written = 0
                var pendingSpace = false
                var started = false
                for index in 0..<src.count {
                    let byte = base[index]
                    if byte == 32 || (byte >= 9 && byte <= 13) {
                        if started { pendingSpace = true }
                        continue
                    }
                    if pendingSpace {
                        out[written] = 32
                        written += 1
                        pendingSpace = false
                    }
                    started = true
                    out[written] = (byte >= 65 && byte <= 90) ? byte &+ 32 : byte
                    written += 1
                }
                return written
            }
            return result
        }) {
            return fast
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(count)
        var pendingSpace = false
        var started = false
        for byte in utf8 {
            if byte >= 128 { return nil }
            if byte == 32 || (byte >= 9 && byte <= 13) {
                if started { pendingSpace = true }
                continue
            }
            if pendingSpace {
                bytes.append(32)
                pendingSpace = false
            }
            started = true
            bytes.append((byte >= 65 && byte <= 90) ? byte &+ 32 : byte)
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Arms one tool action from the latest partial and runs it only when the final words are still that action.
/// A revision drops the armed action. Nothing here launches an app, speaks, or writes.
public struct PartialActionSession: Sendable, Equatable {
    public enum Finish: Equatable, Sendable {
        /// The final words are the armed partial. The caller may run that one action.
        case runArmed(String)
        /// An armed action does not match the final words. Do not run it.
        case droppedArmed
        /// Nothing was armed. The caller interprets the final words from scratch.
        case interpretFinal
    }

    public private(set) var gate = PartialActionGate()
    public private(set) var armedKey: String?

    public init() {}

    /// The latest partial. A changed key drops an action that was armed on the previous one.
    public mutating func observe(_ text: String) {
        let previous = gate.lastPartialKey
        gate.observePartial(text)
        if gate.lastPartialKey != previous {
            armedKey = nil
        }
    }

    /// Arm a tool action for this partial. False when the partial is blank or already revised.
    public mutating func arm(_ text: String) -> Bool {
        let key = PartialActionGate.key(text)
        guard !key.isEmpty, key == gate.lastPartialKey else { return false }
        guard gate.mayActOnPartial(text) else { return false }
        armedKey = key
        return true
    }

    /// Whether a tool may act on `text` while a partial is live. With no partial, the words may act.
    public func allowsToolAction(on text: String) -> Bool {
        guard let last = gate.lastPartialKey else { return true }
        return PartialActionGate.key(text) == last
    }

    /// End the turn. The armed action runs only when the final key is that same partial.
    public mutating func finish(_ text: String) -> Finish {
        let finalKey = PartialActionGate.key(text)
        let armed = armedKey
        let committed = gate.committedPartialKey
        armedKey = nil
        gate = PartialActionGate()
        guard let armed else { return .interpretFinal }
        if committed == armed, armed == finalKey { return .runArmed(armed) }
        return .droppedArmed
    }
}
