import Foundation

/// What a keyboard picture says about one shortcut, as plain facts. A pure function of a `ShortcutState` and a
/// `Shortcut`: the voice key machine and the pointing gesture read the same facts, so one rule decides what is a clean
/// press, a release and a larger chord. The facts come from `flagModifiers`, so only a flags event says which
/// modifiers are down.
public struct KeyFacts: Equatable, Sendable {
    /// Every modifier of the key is down. A sided key needs its own physical key, a keyed key needs its key code.
    public let ownDown: Bool
    /// The modifiers down that are not the key's. Fn is left out for a keyed key that does not ask for it, because
    /// a laptop function key carries it by itself.
    public let foreignModifiers: ShortcutModifiers
    /// The other physical key of a sided modifier is down (Left Command beside a Right Command key).
    public let otherSideDown: Bool
    /// A modifier-only key: an ordinary key is down, or one joined the chord. A keyed key: an ordinary key other
    /// than its own is down.
    public let foreignKey: Bool
    /// No modifier and no ordinary key is down.
    public let allUp: Bool

    /// The chord key the caller allows beside a modifier-only key is down.
    public let chordDown: Bool

    public var foreignModifier: Bool { !foreignModifiers.isEmpty || otherSideDown }

    public init(of state: ShortcutState, key: Shortcut, chord: UInt16? = nil) {
        let mods = state.flagModifiers
        let own = key.modifiers
        var down = key.isValid && mods.isSuperset(of: own)
        var foreign = mods.subtracting(own)
        var other = false
        if let code = key.keyCode {
            down = down && state.keysDownBits.contains(code)
            if !own.contains(.function) { foreign.remove(.function) }
            foreignKey = state.keysDownBits.hasOther(besides: code)
            chordDown = false
        } else {
            // The chord key the caller allows is not foreign; any other key, down now or earlier, is.
            foreignKey = state.keysDownBits.hasOther(besides: chord) || state.spoilerBits.hasOther(besides: chord)
            chordDown = chord.map { state.keysDownBits.contains($0) } ?? false
            if key.side != .any {
                let entry: (left: UInt16, right: UInt16)?
                switch own {
                case .control: entry = (59, 62)
                case .option: entry = (58, 61)
                case .shift: entry = (56, 60)
                case .command: entry = (55, 54)
                case .function: entry = (63, 63)
                default: entry = nil
                }
                if let entry {
                    let mine = key.side == .right ? entry.right : entry.left
                    let theirs = key.side == .right ? entry.left : entry.right
                    down = down && state.deviceKeyBits.contains(mine)
                    other = mine != theirs && state.deviceKeyBits.contains(theirs)
                }
            }
        }
        ownDown = down
        foreignModifiers = foreign
        otherSideDown = other
        allUp = mods.isEmpty && state.keysDownBits.isEmpty
    }
}
