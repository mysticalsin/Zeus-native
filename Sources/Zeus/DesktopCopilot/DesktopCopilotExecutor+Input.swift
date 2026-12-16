import AppKit
import ApplicationServices
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import ImageIO
import UniformTypeIdentifiers
import Vision
import ZeusCore

@MainActor
extension DesktopCopilotExecutor {
    static let keyCodes: [String: CGKeyCode] = [
        "enter": 36, "tab": 48, "space": 49, "escape": 53, "backspace": 51, "delete": 117,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "-": 27, "=": 24, ",": 43, ".": 47, "/": 44, "[": 33, "]": 30,
        "a": 0, "b": 11, "c": 8, "d": 2, "e": 14, "f": 3, "g": 5, "h": 4,
        "i": 34, "j": 38, "k": 40, "l": 37, "m": 46, "n": 45, "o": 31, "p": 35,
        "q": 12, "r": 15, "s": 1, "t": 17, "u": 32, "v": 9, "w": 13, "x": 7,
        "y": 16, "z": 6,
        "0": 29, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26,
        "8": 28, "9": 25,
    ]

    func performHeadlessAXPress(
        target: DesktopControlTarget,
        expectedPointer: DesktopPoint,
        mode: DesktopPointerTolerance,
        token: UInt64
    ) async throws -> Bool {
        let poll = Task<DesktopExecutorError?, Never> { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.epoch == token else {
                    DesktopAXScanner.shared.clear()
                    return .cancelled
                }
                if DesktopPointerTolerance.movedDuringAction(mode: mode, expected: expectedPointer, current: Self.currentQuartzPointer())
                    || (self.isBarFocused?() ?? false)
                    || self.userRecentlyTyped() {
                    DesktopAXScanner.shared.clear()
                    return .tookControl
                }
                try? await Task.sleep(for: .milliseconds(35))
            }
            return nil
        }
        let ok = await host.accessibilityPress(target)
        poll.cancel()
        if let pollError = await poll.value {
            throw pollError
        }
        guard token == epoch, !Task.isCancelled else { throw DesktopExecutorError.cancelled }
        return ok
    }

    /// Posts one input event through the host and counts it. Every synthetic input goes through here.
    func postInput(_ event: DesktopInputEvent) throws {
        try host.post(event)
        counters.hidPosts += 1
        switch event {
        case .mouseMove, .click: counters.pointerMoves += 1
        case .scroll, .chord, .unicodeText: break
        }
    }

    // MARK: - Open App / Folder

    func openAppOrFolder(_ canonical: String) async throws {
        if DesktopAppCatalog.isFolder(canonical) {
            let dir: FileManager.SearchPathDirectory? = switch canonical {
            case "desktop": .desktopDirectory
            case "downloads": .downloadsDirectory
            case "documents": .documentDirectory
            case "pictures": .picturesDirectory
            case "videos": .moviesDirectory
            default: nil
            }
            let url: URL? = if let dir {
                FileManager.default.urls(for: dir, in: .userDomainMask).first
            } else {
                FileManager.default.homeDirectoryForCurrentUser
            }
            guard let url else {
                throw DesktopExecutorError.unsupported("Could not locate the \(canonical) folder.")
            }
            guard NSWorkspace.shared.open(url) else {
                throw DesktopExecutorError.unsupported("Could not open the \(canonical) folder.")
            }
            return
        }
        guard let macAppName = DesktopAppCatalog.macApplicationName(for: canonical) else {
            throw DesktopExecutorError.unsupported("Unsupported app: \(canonical).")
        }
        let candidatePaths = [
            "/System/Applications/\(macAppName).app",
            "/System/Applications/Utilities/\(macAppName).app",
            "/Applications/\(macAppName).app",
            NSHomeDirectory() + "/Applications/\(macAppName).app",
        ]
        if let path = candidatePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: config)
            return
        }
        // Fallback to `/usr/bin/open -a` for system apps like System Settings or custom install locations.
        let status: Int32 = await withCheckedContinuation { cont in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-a", macAppName]
            process.terminationHandler = { finished in
                cont.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                cont.resume(returning: -1)
            }
        }
        guard status == 0 else {
            throw DesktopExecutorError.unsupported("Could not open \(macAppName).")
        }
    }

    // MARK: - Low-level Quartz Input Posting

    static func postMouseMove(to point: DesktopPoint) {
        let q = CGPoint(x: point.x, y: point.y)
        CGWarpMouseCursorPosition(q)
        let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: q, mouseButton: .left)
        event?.post(tap: .cghidEventTap)
    }

    static func postMouseClick(at point: DesktopPoint, rightButton: Bool, clickCount: Int) {
        let q = CGPoint(x: point.x, y: point.y)
        let downType: CGEventType = rightButton ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = rightButton ? .rightMouseUp : .leftMouseUp
        let button: CGMouseButton = rightButton ? .right : .left
        for n in 1...max(1, clickCount) {
            for type in [downType, upType] {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: q, mouseButton: button)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    static func postScroll(dy: Int) {
        let amount = Int32(clamping: -dy)
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }

    static func postChord(_ raw: String) throws {
        guard let parsed = DesktopChordValidator.parse(raw),
              let keyCode = keyCodes[parsed.key] else {
            throw DesktopExecutorError.unsupported("Unsupported shortcut: \(raw)")
        }
        var flags: CGEventFlags = []
        for mod in parsed.modifiers {
            switch mod {
            case "primary", "meta": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "ctrl": flags.insert(.maskControl)
            case "alt": flags.insert(.maskAlternate)
            default: break
            }
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    static func postUnicodeText(_ text: String) {
        var idx = text.startIndex
        while idx < text.endIndex {
            let end = text.index(idx, offsetBy: 12, limitedBy: text.endIndex) ?? text.endIndex
            let units = Array(String(text[idx..<end]).utf16)
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                units.withUnsafeBufferPointer {
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: $0.baseAddress)
                }
                event.post(tap: .cghidEventTap)
            }
            idx = end
        }
    }
}
