import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ZeusCore

/// One input the executor asks the system to post. Values only, so a recording poster can compare them.
enum DesktopInputEvent: Equatable, Sendable {
    case mouseMove(to: DesktopPoint)
    case mouseDown(at: DesktopPoint)
    case mouseDragged(to: DesktopPoint)
    case mouseUp(at: DesktopPoint)
    case click(at: DesktopPoint, rightButton: Bool, clickCount: Int)
    case scroll(dy: Int)
    case chord(String)
    case unicodeText(String)
    /// Background tiers: delivered to one process with `postToPid`. They never go through the HID tap and
    /// never move the pointer.
    case backgroundChord(pid: Int32, chord: String)
    case backgroundText(pid: Int32, text: String)
    case backgroundClick(pid: Int32, at: DesktopPoint, rightButton: Bool, clickCount: Int)

    var inputClass: DesktopInputClass {
        switch self {
        case .mouseMove: .pointerMove
        case .mouseDown: .pointerDown
        case .mouseDragged: .pointerDrag
        case .mouseUp: .pointerUp
        case .click: .click
        case .scroll: .scroll
        case .chord: .key
        case .unicodeText: .text
        case .backgroundChord: .backgroundKey
        case .backgroundText: .backgroundText
        case .backgroundClick: .backgroundClick
        }
    }

    var isBackground: Bool {
        switch self {
        case .backgroundChord, .backgroundText, .backgroundClick: true
        default: false
        }
    }

    var movesPointer: Bool {
        switch self {
        case .mouseMove, .mouseDown, .mouseDragged, .mouseUp, .click: true
        default: false
        }
    }
}

/// The state every poster shares: the kill flag, the held mouse button and the two probes the policy asks.
/// A class so the real poster, the recording poster and an event-tap callback all see the same flag.
@MainActor
final class DesktopInputGate {
    let killFlag = DesktopKillFlag()
    /// Where Zeus holds a mouse button down, if it does. Set by a delivered `mouseDown`, cleared by `mouseUp`.
    var heldButton: DesktopPoint?
    /// `IsSecureEventInputEnabled()`: another app (a password field, a terminal's secure keyboard entry)
    /// asked that no process read or inject keystrokes.
    var isSecureInputEnabled: () -> Bool = { IsSecureEventInputEnabled() }
    /// Whether Drive (the other Zeus input driver) is running. Two drivers must never interleave events.
    var isDriveRunning: () -> Bool = { DriveController.shared.isDriving }
}

/// The one door every synthetic input goes through. A conformer supplies `deliver`; the policy, the tag, the
/// kill flag, held-button tracking and counting are the same for the real poster and the recording one.
@MainActor
protocol DesktopInputPoster: AnyObject {
    var gate: DesktopInputGate { get }
    /// Sends one event, already tagged with `tag`. Called only after the policy allowed it.
    func deliver(_ event: DesktopInputEvent, tag: Int64) throws
}

extension DesktopInputPoster {
    /// Applies the policy, delivers the event tagged with `DriveInputAttribution.eventTag`, tracks a held
    /// button and counts the post into `counters`. Throws `DesktopInputRefusal` when the policy says no.
    func post(_ event: DesktopInputEvent, counters: inout DesktopRunCounters) throws {
        let inputClass = event.inputClass
        if let refusal = DesktopInputPolicy.refusal(
            for: inputClass,
            killed: gate.killFlag.isTripped,
            secureInput: inputClass.types && gate.isSecureInputEnabled(),
            driveRunning: inputClass == .pointerUp ? false : gate.isDriveRunning(),
            buttonHeld: gate.heldButton != nil
        ) {
            throw refusal
        }
        if case .unicodeText(let text) = event, text.utf16.count > DesktopTextChunker.maxUnits { throw DesktopInputRefusal.oversizedText }
        if case .backgroundText(_, let text) = event, text.utf16.count > DesktopTextChunker.maxUnits { throw DesktopInputRefusal.oversizedText }
        try deliver(event, tag: DriveInputAttribution.eventTag)
        switch event {
        case .mouseDown(let point): gate.heldButton = point
        case .mouseDragged(let point): if gate.heldButton != nil { gate.heldButton = point }
        case .mouseUp: gate.heldButton = nil
        default: break
        }
        if event.isBackground {
            counters.pidPosts += 1
        } else {
            counters.hidPosts += 1
            if event.movesPointer { counters.pointerMoves += 1 }
        }
    }

    /// Lets go of a held mouse button, if there is one. Allowed whatever the kill flag says: a stop must never
    /// leave a button down.
    func releaseHeldButton(counters: inout DesktopRunCounters) {
        guard let point = gate.heldButton else { return }
        do {
            try post(.mouseUp(at: point), counters: &counters)
        } catch {
            // The only refusal a release can get is "nothing held", and that was checked above.
            gate.heldButton = nil
        }
    }
}

/// The real poster: builds CGEvents, tags each with the Zeus marker and posts them. HID events go to the HID
/// tap; background events go to one process with `postToPid`.
@MainActor
final class SystemInputPoster: DesktopInputPoster {
    let gate = DesktopInputGate()

    func deliver(_ event: DesktopInputEvent, tag: Int64) throws {
        let events = try Self.makeEvents(for: event, tag: tag)
        if case .mouseMove(let point) = event {
            // Warping moves the pointer without an event; the tagged mouse-moved that follows tells every
            // listener (and our own takeover monitor) that Zeus did it.
            CGWarpMouseCursorPosition(CGPoint(x: point.x, y: point.y))
        }
        switch event {
        case .backgroundChord(let pid, _), .backgroundText(let pid, _), .backgroundClick(let pid, _, _, _):
            for cgEvent in events { cgEvent.postToPid(pid_t(pid)) }
        default:
            for cgEvent in events { cgEvent.post(tap: .cghidEventTap) }
        }
    }

    /// Builds the CGEvents for `event`, every one tagged with `tag`, and posts nothing. Tests read the tag back.
    static func makeEvents(for event: DesktopInputEvent, tag: Int64) throws -> [CGEvent] {
        var built: [CGEvent] = []
        func tagged(_ cgEvent: CGEvent?) throws -> CGEvent {
            guard let cgEvent else { throw DesktopExecutorError.unsupported("The system refused to build an input event.") }
            cgEvent.setIntegerValueField(.eventSourceUserData, value: tag)
            return cgEvent
        }
        func mouse(_ type: CGEventType, _ point: DesktopPoint, button: CGMouseButton = .left, clickState: Int64? = nil) throws -> CGEvent {
            let cgEvent = try tagged(CGEvent(
                mouseEventSource: nil, mouseType: type,
                mouseCursorPosition: CGPoint(x: point.x, y: point.y), mouseButton: button
            ))
            if let clickState { cgEvent.setIntegerValueField(.mouseEventClickState, value: clickState) }
            return cgEvent
        }
        func clicks(at point: DesktopPoint, rightButton: Bool, clickCount: Int) throws -> [CGEvent] {
            let downType: CGEventType = rightButton ? .rightMouseDown : .leftMouseDown
            let upType: CGEventType = rightButton ? .rightMouseUp : .leftMouseUp
            let button: CGMouseButton = rightButton ? .right : .left
            var out: [CGEvent] = []
            for n in 1...max(1, clickCount) {
                for type in [downType, upType] {
                    out.append(try mouse(type, point, button: button, clickState: Int64(n)))
                }
            }
            return out
        }
        func keys(_ chord: String) throws -> [CGEvent] {
            guard let parsed = DesktopChordValidator.parse(chord),
                  let keyCode = DesktopCopilotExecutor.keyCodes[parsed.key] else {
                throw DesktopExecutorError.unsupported("Unsupported shortcut: \(chord)")
            }
            var flags: CGEventFlags = []
            for modifier in parsed.modifiers {
                switch modifier {
                case "primary", "meta": flags.insert(.maskCommand)
                case "shift": flags.insert(.maskShift)
                case "ctrl": flags.insert(.maskControl)
                case "alt": flags.insert(.maskAlternate)
                default: break
                }
            }
            return try [true, false].map { down in
                let cgEvent = try tagged(CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down))
                cgEvent.flags = flags
                return cgEvent
            }
        }
        func unicode(_ text: String) throws -> [CGEvent] {
            let units = Array(text.utf16)
            return try [true, false].map { down in
                let cgEvent = try tagged(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down))
                cgEvent.flags = []
                units.withUnsafeBufferPointer {
                    cgEvent.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress)
                }
                return cgEvent
            }
        }

        switch event {
        case .mouseMove(let point): built = [try mouse(.mouseMoved, point)]
        case .mouseDown(let point): built = [try mouse(.leftMouseDown, point, clickState: 1)]
        case .mouseDragged(let point): built = [try mouse(.leftMouseDragged, point)]
        case .mouseUp(let point): built = [try mouse(.leftMouseUp, point, clickState: 1)]
        case .click(let point, let rightButton, let clickCount): built = try clicks(at: point, rightButton: rightButton, clickCount: clickCount)
        case .scroll(let dy):
            let amount = Int32(clamping: -dy)
            built = [try tagged(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0))]
        case .chord(let chord), .backgroundChord(_, let chord): built = try keys(chord)
        case .unicodeText(let text), .backgroundText(_, let text): built = try unicode(text)
        case .backgroundClick(_, let point, let rightButton, let clickCount): built = try clicks(at: point, rightButton: rightButton, clickCount: clickCount)
        }
        return built
    }
}
