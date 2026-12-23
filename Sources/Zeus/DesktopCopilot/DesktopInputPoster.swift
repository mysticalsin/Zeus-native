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
    /// The app that was frontmost when the held button went down. The abort Escape of a drag goes only to that
    /// app: after a takeover the key window is usually the person's own app, and it must not get Zeus's key.
    var heldButtonFrontmostPID: pid_t?
    /// Where the held button went down: what a drag carries came from here.
    var heldButtonOrigin: DesktopPoint?
    /// The process owning the topmost ordinary window at a point, `nil` when there is none.
    var windowOwnerPID: (DesktopPoint) -> pid_t? = { DesktopInputGate.systemWindowOwnerPID(at: $0) }
    /// The frontmost app's process id, `nil` when the system names none.
    var frontmostPID: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    /// Whether Zeus itself is the active app.
    var isZeusActive: () -> Bool = { NSApp?.isActive == true }
    /// `IsSecureEventInputEnabled()`: another app (a password field, a terminal's secure keyboard entry)
    /// asked that no process read or inject keystrokes.
    var isSecureInputEnabled: () -> Bool = { IsSecureEventInputEnabled() }
    /// Whether Drive (the other Zeus input driver) is running. Two drivers must never interleave events.
    var isDriveRunning: () -> Bool = { DriveController.shared.isDriving }

    /// Layer 0 only, so menus, overlays and the desktop are not counted. The list is front to back.
    nonisolated static func systemWindowOwnerPID(at point: DesktopPoint) -> pid_t? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in windows where (window[kCGWindowLayer as String] as? Int) == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.contains(CGPoint(x: point.x, y: point.y)) else { continue }
            return window[kCGWindowOwnerPID as String] as? pid_t
        }
        return nil
    }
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
    func post(_ event: DesktopInputEvent, counters: inout DesktopRunCounters, abortingDrag: Bool = false) throws {
        let inputClass: DesktopInputClass = abortingDrag ? .abortKey : event.inputClass
        if let refusal = DesktopInputPolicy.refusal(
            for: inputClass,
            killed: gate.killFlag.isTripped,
            secureInput: inputClass.types && gate.isSecureInputEnabled(),
            driveRunning: (inputClass == .pointerUp || inputClass == .abortKey) ? false : gate.isDriveRunning(),
            buttonHeld: gate.heldButton != nil
        ) {
            throw refusal
        }
        if case .unicodeText(let text) = event, text.utf16.count > DesktopTextChunker.maxUnits { throw DesktopInputRefusal.oversizedText }
        // Read before the press lands: the press itself can bring another app to the front.
        let frontmostAtPress: pid_t? = if case .mouseDown = event { gate.frontmostPID() } else { nil }
        try deliver(event, tag: DriveInputAttribution.eventTag)
        switch event {
        case .mouseDown(let point):
            gate.heldButton = point
            gate.heldButtonFrontmostPID = frontmostAtPress
            gate.heldButtonOrigin = point
        case .mouseDragged(let point): if gate.heldButton != nil { gate.heldButton = point }
        case .mouseUp:
            gate.heldButton = nil
            gate.heldButtonFrontmostPID = nil
            gate.heldButtonOrigin = nil
        default: break
        }
        counters.hidPosts += 1
        if event.movesPointer { counters.pointerMoves += 1 }
    }

    /// Lets go of a held mouse button, if there is one. Allowed whatever the kill flag says: a stop must never
    /// leave a button down. A button still held here means the drag did not finish, and letting go at the last
    /// point would drop what it carries, so a tagged Escape goes first: the app cancels the drag, then the
    /// release lands on nothing. The Escape goes only while the app the drag started in is still frontmost and
    /// Zeus is not active; otherwise the key would reach whatever the person is using now. Then the drag goes
    /// back to where it started before the release, so what it carries lands where it came from, unless another
    /// app's window now covers that point: a release there would drop it into that app. Returns whether an Escape was sent, so the caller can count it as Zeus's own key.
    @discardableResult
    func releaseHeldButton(counters: inout DesktopRunCounters) -> Bool {
        guard var point = gate.heldButton else { return false }
        var sentAbortKey = false
        if let dragPID = gate.heldButtonFrontmostPID, gate.frontmostPID() == dragPID, !gate.isZeusActive() {
            // Best effort: an Escape that cannot be built or sent must not keep the button down.
            sentAbortKey = (try? post(.chord("escape"), counters: &counters, abortingDrag: true)) != nil
        }
        if !sentAbortKey, let origin = gate.heldButtonOrigin {
            let owner = gate.windowOwnerPID(origin)
            // `abortingDrag` lets this one drag event past the kill flag, as it does the Escape.
            if owner == nil || owner == gate.heldButtonFrontmostPID,
               (try? post(.mouseDragged(to: origin), counters: &counters, abortingDrag: true)) != nil {
                point = origin
            }
        }
        do {
            try post(.mouseUp(at: point), counters: &counters)
        } catch {
            // The only refusal a release can get is "nothing held", and that was checked above.
            gate.heldButton = nil
            gate.heldButtonFrontmostPID = nil
            gate.heldButtonOrigin = nil
        }
        return sentAbortKey
    }
}

/// The real poster: builds CGEvents, tags each with the Zeus marker and posts them through the HID tap.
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
        for cgEvent in events { cgEvent.post(tap: .cghidEventTap) }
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
        case .chord(let chord): built = try keys(chord)
        case .unicodeText(let text): built = try unicode(text)
        }
        return built
    }
}
