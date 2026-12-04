import AppKit
import Observation
import ScreenCaptureKit
import SwiftUI
import Vision
import ZeusCore

/// On-demand Screen OCR and Color Picker utilities.
///
/// Nothing starts at launch. Color sampling uses `NSColorSampler` (no Screen Recording needed);
/// Region OCR checks `CGPreflightScreenCaptureAccess()` first and runs Vision off the main actor.
@MainActor
@Observable
final class ScreenUtilitiesController {
    static let shared = ScreenUtilitiesController()

    private(set) var lastColor: ColorWords.Reading?
    private(set) var isSelectingOCR = false

    @ObservationIgnored private var selectionOverlay: OCRRegionOverlay?

    /// Opens the system eyedropper, formats via `ColorWords`, copies HEX to clipboard, and stores all formats.
    func pickColor(topBar: TopBarModel) {
        let sampler = NSColorSampler()
        sampler.show { [weak self, weak topBar] picked in
            MainActor.assumeIsolated {
                guard let picked, let srgb = picked.usingColorSpace(.sRGB) else { return }
                let channels = ColorWords.Channels(
                    red: Int((srgb.redComponent * 255).rounded()),
                    green: Int((srgb.greenComponent * 255).rounded()),
                    blue: Int((srgb.blueComponent * 255).rounded())
                )
                guard let reading = ColorWords.reading(channels) else { return }
                self?.lastColor = reading
                guard let topBar else { return }
                Self.copyPlainString(reading.hex, topBar: topBar)
            }
        }
    }

    func copyLastColorFormat(_ value: String, topBar: TopBarModel) {
        Self.copyPlainString(value, topBar: topBar)
    }

    func clearLastColor() {
        lastColor = nil
    }

    /// Starts click-drag region selection for OCR. Requires Screen Recording; never prompts at launch.
    func startRegionOCR(topBar: TopBarModel) {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            topBar.show(.permission("Screen Recording is off for Zeus.", pane: "Privacy_ScreenCapture"))
            return
        }
        cancelOCRSelection()
        isSelectingOCR = true
        let overlay = OCRRegionOverlay()
        selectionOverlay = overlay
        overlay.begin(
            onComplete: { [weak self, weak topBar] globalRect, screen in
                self?.selectionOverlay = nil
                self?.isSelectingOCR = false
                guard let topBar, let globalRect, let screen else { return }
                Task { @MainActor in
                    await self?.recognizeText(in: globalRect, on: screen, topBar: topBar)
                }
            },
            onCancel: { [weak self] in
                self?.selectionOverlay = nil
                self?.isSelectingOCR = false
            }
        )
    }

    func cancelOCRSelection() {
        selectionOverlay?.cancel()
        selectionOverlay = nil
        isSelectingOCR = false
    }

    /// Writes plain text (`.string` only) to the general pasteboard, stripping rich formatting.
    static func copyPlainString(_ text: String, topBar: TopBarModel) {
        let cleaned = ClipboardAutoClearPolicy.plainText(
            from: text,
            cleanLinks: SettingsStore.shared.bool(ClipboardAutoClearPolicy.cleanLinksSettingID)
        )
        topBar.suppressClipboardReceipt = true
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(cleaned, forType: .string)
        _ = topBar.clipboard.add(cleaned, sourceApp: "Zeus")
        topBar.show(.copied(cleaned))
    }

    /// Pastes arbitrary plain text into the target app while preserving the user's original clipboard content.
    static func pasteTextDirect(_ text: String, topBar: TopBarModel, targetPID: pid_t? = nil) {
        guard !text.isEmpty else { return }
        guard AccessibilityGate.trusted else {
            copyPlainString(text, topBar: topBar)
            return
        }
        let board = NSPasteboard.general
        let snapshot = KeyboardUtilityController.snapshotPasteboard(board)
        topBar.suppressClipboardReceipt = true
        board.clearContents()
        board.setString(text, forType: .string)
        let injectedChange = board.changeCount
        let myPID = ProcessInfo.processInfo.processIdentifier
        let pasteAndRestore: @MainActor () -> Void = {
            Self.postCmdV()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                guard board.changeCount == injectedChange else { return }
                topBar.suppressClipboardReceipt = true
                KeyboardUtilityController.restorePasteboard(snapshot, to: board)
            }
        }
        if let pid = targetPID, pid > 0, pid != myPID {
            NSRunningApplication(processIdentifier: pid)?.activate()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                pasteAndRestore()
            }
        } else {
            pasteAndRestore()
        }
    }

    /// Strips formatting from whatever text is currently on the pasteboard, pastes into the target app,
    /// and restores the original rich pasteboard content afterwards.
    static func pasteWithoutFormatting(topBar: TopBarModel, targetPID: pid_t? = nil) {
        let board = NSPasteboard.general
        guard let raw = board.string(forType: .string), !raw.isEmpty else {
            topBar.show(.hint("No text on the clipboard."))
            return
        }
        let plain = ClipboardAutoClearPolicy.plainText(
            from: raw,
            cleanLinks: SettingsStore.shared.bool(ClipboardAutoClearPolicy.cleanLinksSettingID)
        )
        guard AccessibilityGate.trusted else {
            topBar.suppressClipboardReceipt = true
            board.clearContents()
            board.setString(plain, forType: .string)
            topBar.show(.copied("Plain text ready"))
            return
        }
        pasteTextDirect(plain, topBar: topBar, targetPID: targetPID)
    }

    private static func postCmdV() {
        let source = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) {
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func recognizeText(in globalRect: NSRect, on screen: NSScreen, topBar: TopBarModel) async {
        guard globalRect.width >= 6, globalRect.height >= 6 else { return }
        guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let scale = screen.backingScaleFactor
            let config = SCStreamConfiguration()
            config.width = Int(screen.frame.width * scale)
            config.height = Int(screen.frame.height * scale)
            config.showsCursor = false
            let fullImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

            // Convert AppKit global rect (bottom-left origin) into CGImage top-left pixel coordinates.
            let localX = (globalRect.minX - screen.frame.minX) * scale
            let localYFromTop = (screen.frame.maxY - globalRect.maxY) * scale
            let cropRect = CGRect(
                x: max(0, localX),
                y: max(0, localYFromTop),
                width: min(CGFloat(fullImage.width) - max(0, localX), globalRect.width * scale),
                height: min(CGFloat(fullImage.height) - max(0, localYFromTop), globalRect.height * scale)
            ).integral
            guard let cropped = fullImage.cropping(to: cropRect) else { return }

            let recognized = await Task.detached(priority: .userInitiated) { () -> String in
                Self.runVisionOCR(on: cropped)
            }.value

            if recognized.isEmpty {
                topBar.show(.hint("No text found in that area."))
            } else {
                Self.copyPlainString(recognized, topBar: topBar)
            }
        } catch {
            topBar.show(.hint("Could not capture screen text."))
        }
    }

    private nonisolated static func runVisionOCR(on image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            return observations
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return ""
        }
    }
}

/// Full-display crosshair drag panel for choosing an OCR capture region. Excluded from screen capture.
@MainActor
private final class OCRRegionOverlay {
    private var panels: [NSPanel] = []
    private var keyMonitors: [Any] = []
    private var active = false

    func begin(
        onComplete: @escaping @MainActor (NSRect?, NSScreen?) -> Void,
        onCancel: @escaping @MainActor @Sendable () -> Void
    ) {
        teardown()
        active = true
        NSCursor.crosshair.push()
        keyMonitors = Self.installEscapeMonitors { [weak self] in
            self?.teardown()
            onCancel()
        }
        for screen in NSScreen.screens {
            let panel = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.animationBehavior = .none
            panel.isOpaque = false
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.08)
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)

            let view = OCRDragView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onFinish = { [weak self] localRect in
                self?.teardown()
                guard let localRect else {
                    onCancel()
                    return
                }
                let global = NSRect(
                    x: screen.frame.minX + localRect.minX,
                    y: screen.frame.minY + localRect.minY,
                    width: localRect.width,
                    height: localRect.height
                )
                onComplete(global, screen)
            }
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func cancel() {
        teardown()
    }

    private func teardown() {
        guard active else { return }
        active = false
        NSCursor.pop()
        for monitor in keyMonitors { NSEvent.removeMonitor(monitor) }
        keyMonitors.removeAll()
        for panel in panels {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }

    private nonisolated static func installEscapeMonitors(onEscape: @escaping @MainActor @Sendable () -> Void) -> [Any] {
        var monitors: [Any] = []
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            if event.keyCode == 53 {
                Task { @MainActor in onEscape() }
                return nil
            }
            return event
        }) {
            monitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            if event.keyCode == 53 {
                Task { @MainActor in onEscape() }
            }
        }) {
            monitors.append(global)
        }
        return monitors
    }
}

private final class OCRDragView: NSView {
    var onFinish: ((NSRect?) -> Void)?
    private var startPoint: NSPoint?
    private var currentRect: NSRect?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        startPoint = nil
        currentRect = nil
        onFinish?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentRect = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        currentRect = NSRect(
            x: min(start.x, point.x),
            y: min(start.y, point.y),
            width: abs(point.x - start.x),
            height: abs(point.y - start.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let rect = currentRect
        startPoint = nil
        currentRect = nil
        onFinish?(rect)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let rect = currentRect, rect.width > 1, rect.height > 1 else { return }
        NSColor(Theme.accent).withAlphaComponent(0.14).setFill()
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        path.fill()
        NSColor(Theme.accent).setStroke()
        path.lineWidth = 1.5
        let dash: [CGFloat] = [5, 4]
        path.setLineDash(dash, count: 2, phase: 0)
        path.stroke()
    }
}
