import AppKit
import CoreGraphics
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import ZeusCore

/// Captures every display (ZEUS's own windows excluded), crisp up to 1920 px long side, JPEG 0.82,
/// the cursor's screen first. Returns [] without Screen Recording permission.
@MainActor
enum ScreenCapture {
    struct CaptureOutcome: Sendable {
        let shots: [ScreenShot]
        let permissionDenied: Bool
        let timedOut: Bool
    }

    private(set) static var lastPermissionDenied = false

    static func captureAll() async -> [ScreenShot] {
        await captureAllDetailed().shots
    }

    static func captureAllDetailed(timeoutSeconds: Double = 2.5) async -> CaptureOutcome {
        guard CGPreflightScreenCaptureAccess() else {
            lastPermissionDenied = true
            return CaptureOutcome(shots: [], permissionDenied: true, timedOut: false)
        }
        let mouse = NSEvent.mouseLocation
        let screenSpecs: [DisplaySpec] = NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            return DisplaySpec(id: id, frame: screen.frame, backingScale: Double(screen.backingScaleFactor))
        }
        let ownWindowIDs = Set((NSApp?.windows ?? []).map(\.windowNumber)).union(GuidanceOverlayRegistry.shared.windowIDs)
        let overlayIDs = GuidanceOverlayRegistry.shared.windowIDs
        let ownPID = ProcessInfo.processInfo.processIdentifier

        let box = CaptureRaceBox()
        let outcome: CaptureOutcome = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard box.install(continuation: continuation) else {
                    continuation.resume(returning: CaptureOutcome(shots: [], permissionDenied: false, timedOut: false))
                    return
                }
                let captureTask = Task.detached(priority: .userInitiated) {
                    let result = await Self.captureDisplaysOffMain(
                        screenSpecs: screenSpecs,
                        mouse: mouse,
                        ownPID: ownPID,
                        ownWindowIDs: ownWindowIDs,
                        overlayIDs: overlayIDs
                    )
                    _ = box.finish(result)
                }
                let timeoutTask = Task.detached(priority: .utility) {
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    guard !Task.isCancelled else { return }
                    let timedOut = CaptureOutcome(shots: [], permissionDenied: false, timedOut: true)
                    if box.finish(timedOut) {
                        NSLog("[ZEUS] screen capture timed out after %.1fs", timeoutSeconds)
                    }
                }
                box.attach(captureTask: captureTask, timeoutTask: timeoutTask)
            }
        } onCancel: {
            _ = box.finish(CaptureOutcome(shots: [], permissionDenied: false, timedOut: false))
        }
        lastPermissionDenied = outcome.permissionDenied
        return outcome
    }

    private final class CaptureRaceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false
        private var continuation: CheckedContinuation<CaptureOutcome, Never>?
        private var captureTask: Task<Void, Never>?
        private var timeoutTask: Task<Void, Never>?

        func install(continuation: CheckedContinuation<CaptureOutcome, Never>) -> Bool {
            lock.withLock {
                guard !finished else { return false }
                self.continuation = continuation
                return true
            }
        }

        func attach(captureTask: Task<Void, Never>, timeoutTask: Task<Void, Never>) {
            let cancelImmediately: Bool = lock.withLock {
                if finished { return true }
                self.captureTask = captureTask
                self.timeoutTask = timeoutTask
                return false
            }
            if cancelImmediately {
                captureTask.cancel()
                timeoutTask.cancel()
            }
        }

        @discardableResult
        func finish(_ outcome: CaptureOutcome) -> Bool {
            let (won, cont, cap, to): (Bool, CheckedContinuation<CaptureOutcome, Never>?, Task<Void, Never>?, Task<Void, Never>?) = lock.withLock {
                guard !finished else { return (false, nil, nil, nil) }
                finished = true
                let c = continuation
                let ct = captureTask
                let tt = timeoutTask
                continuation = nil
                captureTask = nil
                timeoutTask = nil
                return (true, c, ct, tt)
            }
            guard won else { return false }
            cap?.cancel()
            to?.cancel()
            cont?.resume(returning: outcome)
            return true
        }
    }

    /// Screenshot pixels (top-left origin) -> global AppKit point (bottom-left origin).
    /// A pixel outside the image is not pulled back onto it.
    static func globalPoint(x: Int, y: Int, on shot: ScreenShot) -> CGPoint? {
        PresentPointMapping.screenPoint(x: x, y: y, screen: 1, in: [shot])
    }

    private struct DisplaySpec: Sendable {
        let id: CGDirectDisplayID
        let frame: CGRect
        let backingScale: Double
    }

    private nonisolated static func captureDisplaysOffMain(
        screenSpecs: [DisplaySpec],
        mouse: CGPoint,
        ownPID: pid_t,
        ownWindowIDs: Set<Int>,
        overlayIDs: Set<Int>
    ) async -> CaptureOutcome {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            let ns = error as NSError
            let denied = ScreenCaptureSizing.isPermissionDenied(domain: ns.domain, code: ns.code)
            NSLog("[ZEUS] screen capture content failed (denied=%@): %@", denied ? "yes" : "no", String(describing: error))
            return CaptureOutcome(shots: [], permissionDenied: denied, timedOut: false)
        }
        guard !Task.isCancelled else {
            return CaptureOutcome(shots: [], permissionDenied: false, timedOut: false)
        }

        let ownApps = content.applications.filter { $0.processID == ownPID }
        let exceptedIDs = GuidanceCaptureFilter.exceptedContentWindows(
            candidates: Array(overlayIDs),
            overlayIDs: overlayIDs
        )
        let excepted = content.windows.filter { exceptedIDs.contains(Int($0.windowID)) }
        let ownWindows = content.windows.filter {
            $0.owningApplication?.processID == ownPID || ownWindowIDs.contains(Int($0.windowID))
        }

        struct DisplayCaptureJob: @unchecked Sendable {
            let order: Int
            let displayID: CGDirectDisplayID
            let spec: DisplaySpec
            let filter: SCContentFilter
            let configuration: SCStreamConfiguration
        }

        struct SingleCaptureResult: Sendable {
            let order: Int
            let shot: (Data, Int, Int, CGRect)?
            let cursor: CGPoint?
            let permissionDenied: Bool
        }

        var jobs: [DisplayCaptureJob] = []
        for (order, display) in content.displays.enumerated() {
            guard let spec = screenSpecs.first(where: { $0.id == display.displayID }) else { continue }
            guard let size = ScreenCaptureSizing.pixelSize(
                displayWidth: Double(spec.frame.width),
                displayHeight: Double(spec.frame.height),
                backingScale: spec.backingScale
            ) else { continue }

            let configuration = SCStreamConfiguration()
            configuration.width = size.width
            configuration.height = size.height
            configuration.showsCursor = false
            configuration.scalesToFit = true
            configuration.captureResolution = .best
            configuration.colorSpaceName = CGColorSpace.sRGB

            let filter: SCContentFilter
            if !ownApps.isEmpty {
                filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: excepted)
            } else {
                filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            }
            jobs.append(DisplayCaptureJob(order: order, displayID: display.displayID, spec: spec, filter: filter, configuration: configuration))
        }

        var rawResults: [SingleCaptureResult] = []
        rawResults.reserveCapacity(jobs.count)
        await withTaskGroup(of: SingleCaptureResult.self) { group in
            for job in jobs {
                group.addTask {
                    guard !Task.isCancelled else {
                        return SingleCaptureResult(order: job.order, shot: nil, cursor: nil, permissionDenied: false)
                    }
                    do {
                        let image = try await SCScreenshotManager.captureImage(contentFilter: job.filter, configuration: job.configuration)
                        guard let jpeg = encodeJPEG(image, quality: 0.82) else {
                            return SingleCaptureResult(order: job.order, shot: nil, cursor: nil, permissionDenied: false)
                        }
                        let cursor = ScreenCaptureSizing.containsCursor(mouse, in: job.spec.frame)
                            ? ScreenAwareness.cursorPixel(mouse, frame: job.spec.frame, width: image.width, height: image.height)
                            : nil
                        return SingleCaptureResult(order: job.order, shot: (jpeg, image.width, image.height, job.spec.frame), cursor: cursor, permissionDenied: false)
                    } catch {
                        let ns = error as NSError
                        let denied = ScreenCaptureSizing.isPermissionDenied(domain: ns.domain, code: ns.code)
                        NSLog("[ZEUS] display %u capture failed: %@", job.displayID, String(describing: error))
                        return SingleCaptureResult(order: job.order, shot: nil, cursor: nil, permissionDenied: denied)
                    }
                }
            }
            for await result in group {
                rawResults.append(result)
            }
        }
        rawResults.sort { $0.order < $1.order }

        var captured: [(shot: (Data, Int, Int, CGRect), cursor: CGPoint?)] = []
        var sawPermissionDenied = false
        for result in rawResults {
            if result.permissionDenied { sawPermissionDenied = true }
            if let shot = result.shot {
                captured.append((shot, result.cursor))
            }
        }

        if captured.isEmpty && sawPermissionDenied {
            return CaptureOutcome(shots: [], permissionDenied: true, timedOut: false)
        }

        let ordered = captured.filter { $0.cursor != nil } + captured.filter { $0.cursor == nil }
        let shots = ordered.enumerated().map { index, item in
            let (jpeg, width, height, frame) = item.shot
            var label = "screen \(index + 1) of \(ordered.count)"
            // "Point while you hold the talk key": the model gets where the pointer is, not only which screen.
            if let cursor = item.cursor {
                label += ", cursor is on this screen at x=\(Int(cursor.x)) y=\(Int(cursor.y)) pixels (primary focus)"
            }
            label += " (image dimensions: \(width)x\(height) pixels)"
            return ScreenShot(jpegData: jpeg, label: label, pixelWidth: width, pixelHeight: height, displayFrame: frame)
        }
        return CaptureOutcome(shots: shots, permissionDenied: false, timedOut: false)
    }

    private nonisolated static func encodeJPEG(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
