import AppKit
import ScreenCaptureKit
import ZeusCore

/// Captures every display (ZEUS's own windows excluded), longest side 1280 px, JPEG 0.8,
/// the cursor's screen first. Returns [] without Screen Recording permission.
@MainActor
enum ScreenCapture {
    static func captureAll() async -> [ScreenShot] {
        guard CGPreflightScreenCaptureAccess() else { return [] }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            NSLog("[ZEUS] screen capture failed: %@", String(describing: error))
            return []
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }
        let mouse = NSEvent.mouseLocation

        var captured: [(shot: (Data, Int, Int, CGRect), cursor: CGPoint?)] = []
        for display in content.displays {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == display.displayID }) else { continue }
            let frame = screen.frame
            guard let pixels = ScreenCapturePlan.pixels(width: Double(frame.width), height: Double(frame.height)) else { continue }
            do {
                let configuration = SCStreamConfiguration()
                configuration.width = pixels.width
                configuration.height = pixels.height
                configuration.showsCursor = false
                let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                guard let jpeg = NSBitmapImageRep(cgImage: image)
                    .representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { continue }
                let cursor = frame.contains(mouse)
                    ? ScreenAwareness.cursorPixel(mouse, frame: frame, width: image.width, height: image.height) : nil
                captured.append(((jpeg, image.width, image.height, frame), cursor))
            } catch {
                // One display can fail without dropping the captures that already succeeded.
                NSLog("[ZEUS] screen capture skipped display %@", String(display.displayID))
            }
        }

        let ordered = captured.filter { $0.cursor != nil } + captured.filter { $0.cursor == nil }
        return ordered.enumerated().map { index, item in
            let (jpeg, width, height, frame) = item.shot
            var label = "screen \(index + 1) of \(ordered.count)"
            // "Point while you hold the talk key": the model gets where the pointer is, not only which screen.
            if let cursor = item.cursor {
                label += ", cursor is on this screen at x=\(Int(cursor.x)) y=\(Int(cursor.y)) pixels (primary focus)"
            }
            label += " (image dimensions: \(width)x\(height) pixels)"
            return ScreenShot(jpegData: jpeg, label: label, pixelWidth: width, pixelHeight: height, displayFrame: frame)
        }
    }

    /// Screenshot pixels (top-left origin) → global AppKit point (bottom-left origin).
    /// A pixel outside the image is not pulled back onto it.
    static func globalPoint(x: Int, y: Int, on shot: ScreenShot) -> CGPoint? {
        PresentPointMapping.screenPoint(x: x, y: y, screen: 1, in: [shot])
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
