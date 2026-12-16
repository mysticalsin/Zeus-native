import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ZeusCore
@testable import Zeus

/// A fake note app behind the `DesktopHost` seam. The real `DesktopCopilotExecutor` and `DesktopCopilotAgent`
/// run against it with no display, no Accessibility, no posted events and no real waiting. Test support only.
///
/// - Frames: a scripted sequence of synthetic images. The note app "reacts" (moves to the next frame) when an
///   input is posted or an AXPress lands. Every capture really encodes a small JPEG, so encodes are counted.
/// - AX tree: scripted controls, a menu bar (titles, paths, shortcuts, enabled state), a notification source
///   and an Apple Event sink, so later affordance and world-model lanes can be benchmarked on it.
/// - Input: a recording poster. Nothing is ever sent to the system.
/// - Clock: a fake clock. `sleep` advances it and returns at once. Every delay below is SIMULATED.
/// - Transcript and model: a scripted transcript and a scripted streaming model with simulated delays.
@MainActor
final class SyntheticDesktop: DesktopHost {
    /// Delays the fake clock charges. They are simulated, not measured, and the bench labels them so.
    struct SimulatedDelays: Codable, Equatable {
        var transcriptMs = 120
        var captureMs = 17
        var accessibilitySnapshotMs = 40
        var modelFirstLineMs = 300
        var modelRestOfReplyMs = 150
    }

    struct MenuItem: Equatable {
        var title: String
        var path: [String]
        var shortcut: String?
        var enabled: Bool
    }

    enum AXNotification: Equatable {
        case focusedElementChanged(String)
        case valueChanged(String)
        case windowCreated(String)
        case menuOpened(String)
    }

    struct AppleEvent: Equatable {
        var bundleID: String
        var eventClass: String
        var eventID: String
        var parameters: [String: String]
    }

    // MARK: Clock
    private(set) var clockMs: Double = 1_000_000
    private(set) var sleepRequestsMs: [Int] = []
    var fixedSleepMs: Int { sleepRequestsMs.reduce(0, +) }
    var delays = SimulatedDelays()

    // MARK: Frames
    /// One gray level per frame. The image is 160 x 90, so each capture costs a real but small JPEG encode.
    var frameFillSequence: [UInt8] = [40, 90, 140, 190, 230]
    private(set) var frameIndex = 0
    private(set) var captureCount = 0
    private(set) var jpegEncodeCount = 0
    let displayBounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)

    // MARK: AX
    var controls: [DesktopRawControl] = [
        DesktopRawControl(id: "save", role: .button, name: "Save", x: 120, y: 120, width: 80, height: 30),
        DesktopRawControl(id: "share", role: .button, name: "Share", x: 220, y: 120, width: 80, height: 30),
    ]
    let windowID = "synthetic-note-window"
    private(set) var accessibilitySnapshotCount = 0
    private(set) var pressedControlIDs: [String] = []
    var focusedElementIsSecureValue = false

    // MARK: Menu bar, notifications, Apple Events
    var menuBar: [MenuItem] = [
        MenuItem(title: "New Note", path: ["File", "New Note"], shortcut: "cmd+n", enabled: true),
        MenuItem(title: "Save", path: ["File", "Save"], shortcut: "cmd+s", enabled: true),
        MenuItem(title: "Undo", path: ["Edit", "Undo"], shortcut: "cmd+z", enabled: false),
        MenuItem(title: "Copy", path: ["Edit", "Copy"], shortcut: "cmd+c", enabled: true),
    ]
    private var notificationObservers: [(AXNotification) -> Void] = []
    private(set) var emittedNotifications: [AXNotification] = []
    private(set) var sentAppleEvents: [AppleEvent] = []

    // MARK: Input
    private(set) var postedEvents: [DesktopInputEvent] = []
    /// Called after each recorded event. The stop-mid-run case uses it to press Stop at a chosen moment.
    var onPost: ((DesktopInputEvent) -> Void)?

    // MARK: Transcript and model
    var scriptedTranscript = "synthetic request"
    /// One reply per model call, in order. A reply is streamed as two chunks split at the first newline.
    var modelReplies: [String] = []
    private(set) var modelRequestCount = 0

    init() {}

    func reset() {
        clockMs = 1_000_000
        sleepRequestsMs = []
        frameIndex = 0
        captureCount = 0
        jpegEncodeCount = 0
        accessibilitySnapshotCount = 0
        pressedControlIDs = []
        postedEvents = []
        emittedNotifications = []
        sentAppleEvents = []
        modelRequestCount = 0
    }

    func advanceClock(byMs milliseconds: Int) { clockMs += Double(milliseconds) }

    // MARK: Menu bar, notifications, Apple Events

    func subscribeToNotifications(_ observer: @escaping (AXNotification) -> Void) {
        notificationObservers.append(observer)
    }

    func emit(_ notification: AXNotification) {
        emittedNotifications.append(notification)
        for observer in notificationObservers { observer(notification) }
    }

    func sendAppleEvent(_ event: AppleEvent) { sentAppleEvents.append(event) }

    func enabledMenuItem(path: [String]) -> MenuItem? {
        menuBar.first { $0.path == path && $0.enabled }
    }

    // MARK: DesktopHost

    private func appReacts() {
        if frameIndex < frameFillSequence.count - 1 { frameIndex += 1 }
        emit(.valueChanged("note-body"))
    }

    func captureDisplayFrame() async -> DesktopRawCapture? {
        captureCount += 1
        advanceClock(byMs: delays.captureMs)
        let fill = frameFillSequence[min(frameIndex, frameFillSequence.count - 1)]
        guard let jpeg = Self.encodeJPEG(fill: fill) else { return nil }
        jpegEncodeCount += 1
        return DesktopRawCapture(jpegData: jpeg, displayBounds: displayBounds, jpegEncodes: 1)
    }

    func accessibilitySnapshot() async -> DesktopControlSnapshot? {
        accessibilitySnapshotCount += 1
        advanceClock(byMs: delays.accessibilitySnapshotMs)
        return DesktopControlSnapshot(windowID: windowID, controls: controls)
    }

    func accessibilityStillMatches(_ target: DesktopControlTarget) async -> Bool { true }

    func accessibilityPress(_ target: DesktopControlTarget) async -> Bool {
        pressedControlIDs.append(target.control.id)
        appReacts()
        return true
    }

    func focusedElementIsSecure() -> Bool { focusedElementIsSecureValue }

    func post(_ event: DesktopInputEvent) throws {
        postedEvents.append(event)
        appReacts()
        onPost?(event)
    }

    func pointerLocation() -> DesktopPoint { DesktopPoint(x: 700, y: 450) }
    func secondsSinceLastKeyDown() -> TimeInterval { 1_000 }
    func nowMs() -> Double { clockMs }

    func sleep(milliseconds: Int) async {
        guard !Task.isCancelled else { return }
        sleepRequestsMs.append(milliseconds)
        advanceClock(byMs: milliseconds)
        await Task.yield()
    }

    func modelProviderOverride() -> BrainProvider? {
        modelReplies.isEmpty ? nil : SyntheticModel(desktop: self)
    }

    fileprivate func nextModelReply() -> String? {
        defer { modelRequestCount += 1 }
        return modelRequestCount < modelReplies.count ? modelReplies[modelRequestCount] : nil
    }

    // MARK: JPEG

    static func encodeJPEG(fill: UInt8, width: Int = 160, height: Int = 90) -> Data? {
        var pixels = [UInt8](repeating: fill, count: width * height * 4)
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        let image: CGImage? = pixels.withUnsafeMutableBytes { raw in
            CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        }
        guard let image else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// A scripted streaming model. The first chunk ends with a newline, so `model_first_line` is a real stage;
/// the rest arrives after the simulated delay. Delays are charged to the fake clock when the consumer asks for
/// the next piece (pull, not push), so the first line is delivered at its own instant and the consumer can mark
/// it before the rest of the reply is charged. Nothing is ever waited for.
private struct SyntheticModel: BrainProvider, @unchecked Sendable {
    let desktop: SyntheticDesktop
    let id: ProviderID = .anthropicAPI
    let capabilities: ProviderCapabilities = [.images, .streaming]
    func healthCheck() async -> ProviderHealth { .ready(version: "synthetic") }
    func cancel(turn: UUID) async {}

    /// Where one stream is in its script. Touched only from the main actor, inside the unfolding closure.
    private final class Cursor: @unchecked Sendable {
        var reply: String?
        var piece = 0
    }

    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        let cursor = Cursor()
        let desktop = desktop
        return AsyncThrowingStream(unfolding: {
            await MainActor.run { () -> BrainEvent? in
                if cursor.piece == 0 {
                    guard let reply = desktop.nextModelReply() else { return nil }
                    cursor.reply = reply
                }
                defer { cursor.piece += 1 }
                switch cursor.piece {
                case 0:
                    desktop.advanceClock(byMs: desktop.delays.modelFirstLineMs)
                    return .textDelta("{\"answer\":\"\",\n")
                case 1:
                    desktop.advanceClock(byMs: desktop.delays.modelRestOfReplyMs)
                    return .textDelta(cursor.reply ?? "")
                case 2:
                    return .done(nil)
                default:
                    return nil
                }
            }
        })
    }
}
