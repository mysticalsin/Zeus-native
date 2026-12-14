import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import ZeusCore

/// Lists the connected displays. Injectable so the page can be rendered and tested with fake displays.
protocol RecordlyDisplayListing {
    @MainActor func displays() -> [RecordlySourceSelection.CatalogSnapshot.Display]
}

/// The real displays. Needs no Screen Recording permission: it reads AppKit and CoreGraphics display state only.
struct RecordlySystemDisplays: RecordlyDisplayListing {
    @MainActor func displays() -> [RecordlySourceSelection.CatalogSnapshot.Display] { RecordlyDisplays.current() }
}

enum RecordlyDisplays {
    /// Main display first (the one with the menu bar), then left to right.
    @MainActor static func current() -> [RecordlySourceSelection.CatalogSnapshot.Display] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        let main = CGMainDisplayID()
        var names: [UInt32: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                names[number.uint32Value] = screen.localizedName
            }
        }
        let listed = ids.prefix(Int(count)).filter { $0 != 0 }.map { id in
            RecordlySourceSelection.CatalogSnapshot.Display(
                id: id, frame: CGDisplayBounds(id), stableID: stableID(id), name: names[id], isMain: id == main
            )
        }
        return listed.sorted { a, b in
            if a.isMain != b.isMain { return a.isMain }
            return a.frame.minX < b.frame.minX
        }
    }

    /// CGDisplayCreateUUIDFromDisplayID as text: the same display keeps it across unplug and replug.
    static func stableID(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) else { return nil }
        return text as String
    }

    enum ThumbnailResult: @unchecked Sendable {
        case image(CGImage)
        case permissionDenied
        case unavailable(String)
    }

    /// One still of a display for the preview stage. Returns nil without touching ScreenCaptureKit unless Screen
    /// Recording is already granted (a preflight check, never a prompt).
    static func thumbnail(displayID: UInt32) async -> CGImage? {
        if case .image(let img) = await captureDisplayThumbnail(displayID: displayID) {
            return img
        }
        return nil
    }

    /// Captures a sharp, aspect-accurate display preview excluding Zeus's own windows and classifying Sequoia -3801 denials.
    static func captureDisplayThumbnail(displayID: UInt32, timeoutSeconds: Double = 3.0) async -> ThumbnailResult {
        guard RecordlyPermissionGate.screenRecordingReady() else { return .permissionDenied }
        return await withBoundedTimeout(seconds: timeoutSeconds) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }),
                      display.width > 0, display.height > 0 else {
                    return .unavailable("Display is not ready yet.")
                }
                let ownPID = ProcessInfo.processInfo.processIdentifier
                let ownBundle = Bundle.main.bundleIdentifier
                let excluded = content.windows.filter { window in
                    guard let app = window.owningApplication else { return false }
                    return app.processID == ownPID || (ownBundle != nil && app.bundleIdentifier == ownBundle)
                }
                let targetWidth = 960
                let rawHeight = max(2, targetWidth * display.height / display.width)
                let evenHeight = max(2, rawHeight & ~1)
                let configuration = SCStreamConfiguration()
                configuration.width = targetWidth
                configuration.height = evenHeight
                configuration.scalesToFit = true
                configuration.showsCursor = true
                configuration.colorSpaceName = CGColorSpace.sRGB
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                return .image(image)
            } catch {
                if isPermissionDenied(error) {
                    return .permissionDenied
                }
                return .unavailable("Screen preview is refreshing...")
            }
        }
    }

    /// Captures a preview of a single desktop window when Screen Recording is already granted.
    static func captureWindowThumbnail(windowID: UInt32, timeoutSeconds: Double = 3.0) async -> ThumbnailResult {
        guard RecordlyPermissionGate.screenRecordingReady() else { return .permissionDenied }
        return await withBoundedTimeout(seconds: timeoutSeconds) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                guard let window = content.windows.first(where: { $0.windowID == windowID }),
                      window.frame.width > 1, window.frame.height > 1 else {
                    return .unavailable("Window preview unavailable.")
                }
                let maxSide: CGFloat = 720
                let w = window.frame.width
                let h = window.frame.height
                let scale = min(1.0, min(maxSide / w, maxSide / h))
                let targetWidth = max(2, min(720, Int((w * scale).rounded()) & ~1))
                let evenHeight = max(2, min(720, Int((h * scale).rounded()) & ~1))
                let configuration = SCStreamConfiguration()
                configuration.width = targetWidth
                configuration.height = evenHeight
                configuration.scalesToFit = true
                configuration.showsCursor = false
                configuration.colorSpaceName = CGColorSpace.sRGB
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                return .image(image)
            } catch {
                if isPermissionDenied(error) {
                    return .permissionDenied
                }
                return .unavailable("Window preview is refreshing...")
            }
        }
    }

    private static func isPermissionDenied(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.userDeclined.rawValue
    }

    private static func withBoundedTimeout(
        seconds: Double,
        operation: @escaping @Sendable () async -> ThumbnailResult
    ) async -> ThumbnailResult {
        let box = ThumbnailRaceBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard box.install(continuation: continuation) else {
                    continuation.resume(returning: .unavailable("Screen preview cancelled."))
                    return
                }
                let workTask = Task.detached(priority: .userInitiated) {
                    let result = await operation()
                    _ = box.finish(result)
                }
                let timeoutTask = Task.detached(priority: .utility) {
                    try? await Task.sleep(for: .seconds(seconds))
                    guard !Task.isCancelled else { return }
                    _ = box.finish(.unavailable("Screen preview timed out. Retrying..."))
                }
                box.attach(workTask: workTask, timeoutTask: timeoutTask)
            }
        } onCancel: {
            _ = box.finish(.unavailable("Screen preview cancelled."))
        }
    }

    private final class ThumbnailRaceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false
        private var continuation: CheckedContinuation<ThumbnailResult, Never>?
        private var workTask: Task<Void, Never>?
        private var timeoutTask: Task<Void, Never>?

        func install(continuation: CheckedContinuation<ThumbnailResult, Never>) -> Bool {
            lock.withLock {
                guard !finished else { return false }
                self.continuation = continuation
                return true
            }
        }

        func attach(workTask: Task<Void, Never>, timeoutTask: Task<Void, Never>) {
            let cancelNow = lock.withLock { () -> Bool in
                if finished { return true }
                self.workTask = workTask
                self.timeoutTask = timeoutTask
                return false
            }
            if cancelNow {
                workTask.cancel()
                timeoutTask.cancel()
            }
        }

        func finish(_ result: ThumbnailResult) -> Bool {
            let (cont, work, timeout) = lock.withLock { () -> (CheckedContinuation<ThumbnailResult, Never>?, Task<Void, Never>?, Task<Void, Never>?) in
                guard !finished else { return (nil, nil, nil) }
                finished = true
                defer {
                    continuation = nil
                    workTask = nil
                    timeoutTask = nil
                }
                return (continuation, workTask, timeoutTask)
            }
            work?.cancel()
            timeout?.cancel()
            if let cont {
                cont.resume(returning: result)
                return true
            }
            return false
        }
    }
}
