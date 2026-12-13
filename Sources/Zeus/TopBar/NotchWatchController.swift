import AppKit
import CoreGraphics
import Foundation
import Observation
import ScreenCaptureKit
import Vision
import ZeusCore

/// Opt-in Notch Screen Region Watch controller.
///
/// Lets the user drag any region on screen and monitor it with a configurable rule
/// (Changes, Settles, Contains text, or Reaches number), posting a Notch cue when triggered.
/// Launches off (`notch.watchRegion` defaults false) and installs zero timers until a region
/// is explicitly selected. Never forces a Screen Recording prompt.
@MainActor
@Observable
final class NotchWatchController {
    static let shared = NotchWatchController()

    private(set) var isSelecting = false
    private(set) var isWatching = false
    private(set) var rule: NotchWatchPolicy.Rule = .changes
    var matchText: String = ""
    var thresholdText: String = "100"
    private(set) var lastObservedText: String = ""
    private(set) var lastTriggerSummary: String?
    private(set) var watchedRect: NSRect = .zero

    @ObservationIgnored private var watchedDisplayID: CGDirectDisplayID = 0
    @ObservationIgnored private var watchedScreenFrame: NSRect = .zero
    @ObservationIgnored private var watchedBackingScale: CGFloat = 2
    @ObservationIgnored private var selectionOverlay: OCRRegionOverlay?
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var watchGeneration: UInt64 = 0
    @ObservationIgnored private var pollInFlight = false
    @ObservationIgnored private var previousHash: UInt64?
    @ObservationIgnored private var previousText: String?
    @ObservationIgnored private var settledCount: Int = 0
    @ObservationIgnored private weak var activeTopBar: TopBarModel?

    var enabled: Bool {
        SettingsStore.shared.bool(NotchWatchPolicy.enabledSettingID)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA, enabled else {
            stopWatching()
            return
        }
    }

    func setRule(_ newRule: NotchWatchPolicy.Rule) {
        watchGeneration &+= 1
        pollTask?.cancel()
        pollTask = nil
        pollInFlight = false
        rule = newRule
        previousHash = nil
        previousText = nil
        settledCount = 0
    }

    func startRegionSelection(topBar: TopBarModel) {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        guard CGPreflightScreenCaptureAccess() else {
            topBar.show(.permission("Screen Recording is needed for Region Watch.", pane: "Privacy_ScreenCapture"))
            return
        }
        if !enabled {
            SettingsStore.shared.set(NotchWatchPolicy.enabledSettingID, "true")
        }
        cancelSelection()
        activeTopBar = topBar
        isSelecting = true
        let overlay = OCRRegionOverlay()
        selectionOverlay = overlay
        overlay.begin(
            onComplete: { [weak self, weak topBar] globalRect, screen in
                self?.selectionOverlay = nil
                self?.isSelecting = false
                guard let self, let topBar, let globalRect, let screen,
                      globalRect.width >= 10, globalRect.height >= 10,
                      let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                    return
                }
                self.beginWatching(
                    globalRect: globalRect,
                    displayID: displayID,
                    screenFrame: screen.frame,
                    backingScale: screen.backingScaleFactor,
                    topBar: topBar
                )
            },
            onCancel: { [weak self] in
                self?.selectionOverlay = nil
                self?.isSelecting = false
            }
        )
    }

    func cancelSelection() {
        selectionOverlay?.cancel()
        selectionOverlay = nil
        isSelecting = false
    }

    func stopWatching() {
        watchGeneration &+= 1
        pollTask?.cancel()
        pollTask = nil
        cancelSelection()
        pollTimer?.invalidate()
        pollTimer = nil
        isWatching = false
        pollInFlight = false
        previousHash = nil
        previousText = nil
        settledCount = 0
        watchedRect = .zero
    }

    private func beginWatching(
        globalRect: NSRect,
        displayID: CGDirectDisplayID,
        screenFrame: NSRect,
        backingScale: CGFloat,
        topBar: TopBarModel
    ) {
        stopWatching()
        activeTopBar = topBar
        watchedRect = globalRect
        watchedDisplayID = displayID
        watchedScreenFrame = screenFrame
        watchedBackingScale = max(1, backingScale)
        isWatching = true
        lastTriggerSummary = nil
        topBar.show(.hint("Watching region (\(rule.rawValue))."))

        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            MainActor.assumeIsolated {
                NotchWatchController.shared.pollOnce()
            }
        }
        timer.tolerance = 0.4
        pollTimer = timer
        pollOnce()
    }

    private func pollOnce() {
        guard isWatching, enabled, !pollInFlight, CGPreflightScreenCaptureAccess() else {
            if isWatching && !enabled { stopWatching() }
            return
        }
        pollInFlight = true
        let generation = watchGeneration
        let rect = watchedRect
        let displayID = watchedDisplayID
        let screenFrame = watchedScreenFrame
        let scale = watchedBackingScale
        let currentRule = rule
        let matchNeedle = matchText
        let thresholdVal = Double(thresholdText.trimmingCharacters(in: .whitespacesAndNewlines))
        let prevHash = previousHash
        let prevText = previousText
        let curSettled = settledCount

        pollTask = Task { @MainActor [weak self] in
            let sample = await Self.captureAndAnalyze(
                globalRect: rect,
                displayID: displayID,
                screenFrame: screenFrame,
                scale: scale,
                needsOCR: currentRule == .contains || currentRule == .reaches || currentRule == .changes
            )
            guard let self, !Task.isCancelled, self.watchGeneration == generation else { return }
            self.pollTask = nil
            self.pollInFlight = false
            guard self.isWatching, let sample else { return }
            let evaluation = NotchWatchPolicy.evaluate(
                rule: currentRule,
                previousHash: prevHash,
                currentHash: sample.hash,
                previousText: prevText,
                currentText: sample.text,
                matchText: matchNeedle,
                thresholdValue: thresholdVal,
                settledCount: curSettled
            )
            self.previousHash = sample.hash
            self.previousText = sample.text
            self.lastObservedText = sample.text
            self.settledCount = evaluation.nextSettledCount
            if evaluation.triggered, let summary = evaluation.summary {
                self.lastTriggerSummary = summary
                let tb = self.activeTopBar ?? NotchControllerBridge.controller?.topBar
                tb?.show(.hint("Watch: \(summary)"))
                self.stopWatching()
            }
        }
    }

    private struct RegionSample: Sendable {
        let hash: UInt64
        let text: String
    }

    private nonisolated static func captureAndAnalyze(
        globalRect: NSRect,
        displayID: CGDirectDisplayID,
        screenFrame: NSRect,
        scale: CGFloat,
        needsOCR: Bool
    ) async -> RegionSample? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return nil }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int(screenFrame.width * scale)
            config.height = Int(screenFrame.height * scale)
            config.showsCursor = false
            let fullImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let localX = (globalRect.minX - screenFrame.minX) * scale
            let localYFromTop = (screenFrame.maxY - globalRect.maxY) * scale
            let cropRect = CGRect(
                x: max(0, localX),
                y: max(0, localYFromTop),
                width: min(CGFloat(fullImage.width) - max(0, localX), globalRect.width * scale),
                height: min(CGFloat(fullImage.height) - max(0, localYFromTop), globalRect.height * scale)
            ).integral
            guard let cropped = fullImage.cropping(to: cropRect) else { return nil }
            let hash = computeImageHash(cropped)
            let text = needsOCR ? recognizeFastText(cropped) : ""
            return RegionSample(hash: hash, text: text)
        } catch {
            return nil
        }
    }

    private nonisolated static func computeImageHash(_ image: CGImage) -> UInt64 {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0 }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        var hash: UInt64 = 14695981039346656037
        for byte in pixels {
            // Quantize to suppress 1-bit dithering jitter.
            let q = UInt64(byte >> 3)
            hash ^= q
            hash &*= 1099511628211
        }
        return hash
    }

    private nonisolated static func recognizeFastText(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
            return (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
        } catch {
            return ""
        }
    }
}
