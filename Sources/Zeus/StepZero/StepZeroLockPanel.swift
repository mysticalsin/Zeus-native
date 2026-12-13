import Foundation
#if os(macOS)
import AppKit
#endif

/// The lock card the probe draws while a lock part is up.
///
/// Fixed words, one button, and a ruler. The ruler ignores clicks. A key is a count with no code.
/// The window does not become key, and its sharing type is none. Nothing else is drawn.
public enum StepZeroLockPanel {
    public static let words = "Zeus probe"
    public static let button = "Press"
    public static let width = 360
    public static let height = 88
    public static let rulerTicks = Array(0...10)

    public enum Sharing: String, Sendable, Equatable {
        case none
    }

    public static let sharing = Sharing.none

    public enum Part: String, Sendable, Equatable, CaseIterable {
        case words
        case button
        case ruler
    }

    public static let drawn: [Part] = Part.allCases

    /// What reached the card. `key` has no code.
    public enum Input: Sendable, Equatable {
        case button
        case mouseDown
        case key
    }

    public struct Counts: Sendable, Equatable {
        public var buttonActions: Int
        public var mouseDowns: Int
        public var keyEvents: Int

        public init() {
            buttonActions = 0
            mouseDowns = 0
            keyEvents = 0
        }
    }

    /// The window facts the card is built from. The Mac window reads this value.
    public struct Style: Sendable, Equatable {
        public var canBecomeKey: Bool
        public var canBecomeMain: Bool
        public var acceptsFirstMouse: Bool
        public var ignoresMouseEvents: Bool
        public var hidesOnDeactivate: Bool
        public var isReleasedWhenClosed: Bool
        public var hasShadow: Bool
        public var registersDraggedTypes: Bool
        public var borderless: Bool
        public var nonactivating: Bool
        public var buffered: Bool
        public var deferCreation: Bool
        public var stationary: Bool
        public var ignoresCycle: Bool
        public var fullScreenAuxiliary: Bool
        public var joinsAllSpaces: Bool
        public var shieldingLevel: Bool

        public static let probe = Style(
            canBecomeKey: false,
            canBecomeMain: false,
            acceptsFirstMouse: true,
            ignoresMouseEvents: false,
            hidesOnDeactivate: false,
            isReleasedWhenClosed: false,
            hasShadow: false,
            registersDraggedTypes: false,
            borderless: true,
            nonactivating: true,
            buffered: true,
            deferCreation: false,
            stationary: true,
            ignoresCycle: true,
            fullScreenAuxiliary: true,
            joinsAllSpaces: false,
            shieldingLevel: true
        )
    }

    /// A click on the ruler is not an input. The words are a mouse-down, not a button.
    public static func input(at part: Part) -> Input? {
        switch part {
        case .button:
            return .button
        case .words:
            return .mouseDown
        case .ruler:
            return nil
        }
    }

    public static func record(_ input: Input, into counts: inout Counts) {
        switch input {
        case .button:
            counts.buttonActions += 1
        case .mouseDown:
            counts.mouseDowns += 1
        case .key:
            counts.keyEvents += 1
        }
    }

    /// Records a part that produces an input. The ruler returns false and changes nothing.
    @discardableResult
    public static func accept(_ part: Part, into counts: inout Counts) -> Bool {
        guard let input = input(at: part) else { return false }
        record(input, into: &counts)
        return true
    }
}
