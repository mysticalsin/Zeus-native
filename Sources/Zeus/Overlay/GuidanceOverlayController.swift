import AppKit
import QuartzCore
import SwiftUI
import ZeusCore

/// Transparent, non-activating overlay for guidance marks.
///
/// The full-screen panel ignores the pointer. A click reaches the window underneath,
/// including the Message Zeus field. An approval or close control is a separate panel
/// the size of its hit rect, and that panel does not become key.
@MainActor
final class GuidanceOverlayController {
    private var panels: [Int: GuidancePanel] = [:]
    private var models: [Int: GuidanceCanvasModel] = [:]
    private var hitPanels: [String: GuidancePanel] = [:]
    private var store = GuidanceMarkStore()
    private var lastScreens: [GuidanceDisplay] = []
    private var lastReduceMotion = false
    private var animation: Task<Void, Never>?
    private var clock: OverlaySampleClock = (try? OverlaySampleClock(sampleRate: 48_000, generation: 1))!
    private var generation: UInt64 = 1
    private var announced: String?
    private(set) var policy = GuidanceOverlayPolicy.passive()
    /// A bounded hit control reports here. The full-screen mark does not.
    var onHit: ((GuidanceHitTarget) -> Void)?

    var passiveWindows: [NSWindow] { panels.values.sorted { $0.displayID < $1.displayID } }
    var hitWindows: [NSWindow] { hitPanels.values.sorted { $0.frame.minX < $1.frame.minX } }
    var ownedWindows: [NSWindow] { passiveWindows + hitWindows }

    isolated deinit {
        animation?.cancel()
        GuidanceOverlayRegistry.shared.replace([])
        for panel in panels.values { panel.orderOut(nil) }
        for panel in hitPanels.values { panel.orderOut(nil) }
    }

    /// Replaces turn-scoped marks and keeps user-scoped marks.
    func replaceTurn(with incoming: GuidanceMarkStore, policy: GuidanceOverlayPolicy, screens: [GuidanceDisplay],
                     reduceMotion: Bool, announcement: String?, cue: ComposerOutlineCue = .staticFallback) {
        animation?.cancel()
        animation = nil
        generation &+= 1
        clock.beginGeneration(generation)
        store.clear(scope: .turn)
        for frame in incoming.frames where frame.scope == .turn { store.upsert(frame) }
        for pill in incoming.pills where pill.scope == .turn { store.upsert(pill) }
        let firstShow = announced == nil && (!store.frames.isEmpty || !store.pills.isEmpty)
        self.policy = policy
        self.lastScreens = screens
        self.lastReduceMotion = reduceMotion
        let phraseTimed = cue.source == .phraseOnset && cue.onsetSeconds != nil
        // Reduce Motion still waits for the phrase, then shows the finished stroke.
        render(screens: screens, reduceMotion: reduceMotion, animate: firstShow && phraseTimed, cue: cue)
        if let announcement, announcement != announced, !store.frames.isEmpty || !store.pills.isEmpty {
            announced = announcement
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: announcement,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
        }
    }

    func clear(scope: GuidanceMarkScope) {
        if scope == .turn {
            animation?.cancel()
            animation = nil
            clock.bargeIn()
        }
        store.clear(scope: scope)
        if store.frames.isEmpty, store.pills.isEmpty {
            clearAll()
        } else {
            render(screens: lastScreens, reduceMotion: lastReduceMotion, animate: false, cue: .staticFallback)
        }
    }

    func clearAll() {
        animation?.cancel()
        animation = nil
        clock.bargeIn()
        store.clearAll()
        announced = nil
        retire(Array(panels.values))
        retire(Array(hitPanels.values))
        panels.removeAll()
        models.removeAll()
        hitPanels.removeAll()
        GuidanceOverlayRegistry.shared.replace([])
    }

    private func render(screens: [GuidanceDisplay], reduceMotion: Bool, animate: Bool, cue: ComposerOutlineCue) {
        let layout = GuidanceDisplayLayout(displays: screens)
        let needed = Set(store.frames.map(\.displayID) + store.pills.map(\.displayID))
        let screenIDs = Set(screens.map(\.id))
        for id in panels.keys where !needed.contains(id) || !screenIDs.contains(id) {
            if let panel = panels.removeValue(forKey: id) { retire([panel]) }
            models.removeValue(forKey: id)
        }
        for screen in screens where needed.contains(screen.id) {
            let panel = panels[screen.id] ?? makePanel(frame: screen.frame, displayID: screen.id, ignoresMouse: true, hidesFromAccessibility: true)
            panel.setFrame(screen.frame, display: false)
            panel.ignoresMouseEvents = policy.fullScreenIgnoresMouse
            panel.level = Self.overlayLevel
            panel.collectionBehavior = Self.collectionBehavior(for: policy.spaceBehavior)
            applyCaptureExclusion(panel)
            let model = models[screen.id] ?? GuidanceCanvasModel()
            model.frames = store.frames(on: screen.id)
            model.pills = store.pills(on: screen.id)
            let host: GuidanceClearHost
            if let existing = panel.contentView as? GuidanceClearHost {
                host = existing
            } else {
                host = GuidanceClearHost(rootView: GuidanceOverlayCanvas(model: model))
                host.sizingOptions = []
                host.autoresizingMask = [.width, .height]
                host.makeTransparent()
                panel.contentView = host
            }
            host.frame = CGRect(origin: .zero, size: screen.frame.size)
            host.rootView = GuidanceOverlayCanvas(model: model)
            host.makeTransparent()
            panels[screen.id] = panel
            models[screen.id] = model
            panel.orderFrontRegardless()
        }
        syncHitPanels(layout: layout)
        GuidanceOverlayRegistry.shared.replace(Set(ownedWindows.map(\.windowNumber)))
        if animate {
            for model in models.values {
                model.trim = 0
                model.opacity = 0
            }
            startAnimation(reduceMotion: reduceMotion, cue: cue)
        } else if cue.source != .phraseOnset {
            for model in models.values {
                model.trim = 1
                model.opacity = 1
            }
        }
    }

    private func syncHitPanels(layout: GuidanceDisplayLayout) {
        guard policy.mode == .boundedHits else {
            retire(Array(hitPanels.values))
            hitPanels.removeAll()
            return
        }
        var next: [String: GuidancePanel] = [:]
        for target in policy.hitTargets {
            guard let frame = GuidanceCoordinates.convert(rect: target.overlayRect, from: .overlay, to: .desktop,
                                                          layout: layout, context: GuidanceMapContext(displayID: target.displayID)) else { continue }
            let panel = hitPanels[target.id] ?? makePanel(frame: frame, displayID: target.displayID, ignoresMouse: false, hidesFromAccessibility: false)
            panel.setFrame(frame, display: false)
            panel.ignoresMouseEvents = false
            panel.level = Self.overlayLevel
            panel.collectionBehavior = Self.collectionBehavior(for: policy.spaceBehavior)
            applyCaptureExclusion(panel)
            let view = (panel.contentView as? GuidanceHitView) ?? GuidanceHitView(frame: CGRect(origin: .zero, size: frame.size))
            view.frame = CGRect(origin: .zero, size: frame.size)
            view.onClick = { [weak self] in
                MainActor.assumeIsolated { self?.onHit?(target) }
            }
            view.setAccessibilityElement(true)
            view.setAccessibilityLabel(target.accessibilityLabel)
            view.setAccessibilityRole(.button)
            if panel.contentView !== view { panel.contentView = view }
            next[target.id] = panel
            panel.orderFrontRegardless()
        }
        for (id, panel) in hitPanels where next[id] == nil { retire([panel]) }
        hitPanels = next
    }

    private func startAnimation(reduceMotion: Bool, cue: ComposerOutlineCue) {
        animation?.cancel()
        let activeGeneration = clock.generation
        let activeEpoch = clock.epoch
        let started = Date()
        animation = Task { @MainActor [weak self] in
            let horizon = (cue.onsetSeconds ?? 0) + ComposerOutlineFixture.revealDuration + 0.05
            while !Task.isCancelled {
                guard let self, self.clock.generation == activeGeneration, self.clock.epoch == activeEpoch else { break }
                let time = Date().timeIntervalSince(started)
                let trim = ComposerOutlineMotion.trim(at: time, cue: cue, reduceMotion: reduceMotion)
                let opacity = trim
                self.models.values.forEach {
                    $0.trim = trim
                    $0.opacity = opacity
                }
                if time >= horizon { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private static func collectionBehavior(for spaceBehavior: GuidanceSpaceBehavior) -> NSWindow.CollectionBehavior {
        switch spaceBehavior {
        case .allSpaces:
            return [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        case .activeSpace:
            return [.fullScreenAuxiliary, .moveToActiveSpace, .ignoresCycle]
        }
    }

    private func makePanel(frame: CGRect, displayID: Int, ignoresMouse: Bool, hidesFromAccessibility: Bool) -> GuidancePanel {
        let panel = GuidancePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        ZeusWindowSharing.applyCurrent(to: panel)
        panel.displayID = displayID
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = ignoresMouse
        panel.level = Self.overlayLevel
        panel.collectionBehavior = Self.collectionBehavior(for: policy.spaceBehavior)
        panel.setAccessibilityElement(!hidesFromAccessibility)
        panel.setAccessibilityHidden(hidesFromAccessibility)
        applyCaptureExclusion(panel)
        return panel
    }

    private func applyCaptureExclusion(_ panel: NSPanel) {
        panel.sharingType = .none
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
    }

    private func retire(_ panels: [NSPanel]) {
        for panel in panels {
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    private static let overlayLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
}

@MainActor @Observable
final class GuidanceCanvasModel {
    var frames: [GuidanceFrameMark] = []
    var pills: [GuidancePillMark] = []
    var trim = 1.0
    var opacity = 1.0
}

private struct GuidanceOverlayCanvas: View {
    var model: GuidanceCanvasModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.frames) { frame in
                GuidanceOutlineShape(rect: frame.overlayRect, cornerRadius: frame.cornerRadiusPt, trim: model.trim)
                    .stroke(Color(red: frame.color.red, green: frame.color.green, blue: frame.color.blue, opacity: frame.color.alpha),
                            style: StrokeStyle(lineWidth: CGFloat(frame.strokeWidthPt), lineCap: .round, lineJoin: .round))
                    .accessibilityLabel(frame.accessibilityLabel)
            }
            ForEach(model.pills) { pill in
                Text(pill.text)
                    .font(.system(size: pill.overlayRect.height > 22 ? 12 : 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.11, green: 0.08, blue: 0.08))
                    .frame(width: pill.overlayRect.width, height: pill.overlayRect.height)
                    .background(Color(red: 1, green: 0.969, blue: 0.969), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(red: 227.0 / 255.0, green: 66.0 / 255.0, blue: 66.0 / 255.0), lineWidth: 1))
                    .position(x: pill.overlayRect.midX, y: pill.overlayRect.midY)
                    .accessibilityLabel(pill.accessibilityLabel)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .opacity(model.opacity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
    }
}

private struct GuidanceOutlineShape: Shape {
    var rect: CGRect
    var cornerRadius: Double
    var trim: Double

    func path(in _: CGRect) -> Path {
        let samples = ComposerOutlinePath.samples(rect: rect, cornerRadius: cornerRadius, trim: trim)
        var path = Path()
        guard let first = samples.first else { return path }
        path.move(to: first)
        for point in samples.dropFirst() { path.addLine(to: point) }
        if trim >= 0.999 { path.closeSubpath() }
        return path
    }

    var animatableData: Double {
        get { trim }
        set { trim = newValue }
    }
}

/// The full-screen mark surface. It does not paint a backing color and it does not accept hits.
@MainActor
private final class GuidanceClearHost: NSHostingView<GuidanceOverlayCanvas> {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func makeTransparent() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.isOpaque = false
    }
}

/// Window numbers of the guidance panels. A capture that can see Zeus drops these and keeps the composer.
@MainActor
final class GuidanceOverlayRegistry {
    static let shared = GuidanceOverlayRegistry()
    private(set) var windowIDs: Set<Int> = []
    func replace(_ ids: Set<Int>) { windowIDs = ids }
}

final class GuidancePanel: NSPanel {
    var displayID = 0
    var onHit: ((GuidanceHitTarget) -> Void)?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let passesThrough = MainActor.assumeIsolated { ignoresMouseEvents }
        return passesThrough ? nil : super.accessibilityHitTest(point)
    }
}

private final class GuidanceHitView: NSView {
    var onClick: () -> Void = {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { onClick() }
    override func accessibilityPerformPress() -> Bool {
        onClick()
        return true
    }
}
