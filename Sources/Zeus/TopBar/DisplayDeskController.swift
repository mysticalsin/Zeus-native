import AppKit
import CoreGraphics
import IOKit
import Observation
import SwiftUI
import ZeusCore

/// Dynamic Apple Silicon DDC/CI VCP 0x10 writer via `IOAVService` (no private headers required).
enum ExternalDisplayDDC {
    private typealias CreateWithService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias WriteI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static let createWithService: CreateWithService? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let symbol = dlsym(handle, "IOAVServiceCreateWithService") else { return nil }
        return unsafeBitCast(symbol, to: CreateWithService.self)
    }()

    private static let writeI2C: WriteI2C? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let symbol = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return unsafeBitCast(symbol, to: WriteI2C.self)
    }()

    /// Attempts to write brightness (0...1) to external Apple Silicon DDC/CI displays over I2C.
    /// Returns true if at least one matching `DCPAVServiceProxy` accepted the VCP 0x10 packet.
    nonisolated static func setBrightness(_ unit: Double, targetIndex: Int = 0) -> Bool {
        guard let createWithService, let writeI2C else { return false }
        guard let matching = IOServiceMatching("DCPAVServiceProxy") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }

        var packet = DisplayDeskHardwarePolicy.ddcSetBrightnessPacket(unit: unit)
        var externalIndex = 0
        var wrote = false
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            let location = IORegistryEntryCreateCFProperty(service, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            if location == "Embedded" { continue }
            defer { externalIndex += 1 }
            if targetIndex >= 0, externalIndex != targetIndex { continue }
            guard let avService = createWithService(kCFAllocatorDefault, service)?.takeRetainedValue() else { continue }
            for _ in 0..<2 {
                let status = packet.withUnsafeMutableBytes { bytes -> IOReturn in
                    guard let base = bytes.baseAddress else { return kIOReturnBadArgument }
                    return writeI2C(
                        avService,
                        DisplayDeskHardwarePolicy.ddcChipAddress,
                        DisplayDeskHardwarePolicy.ddcDataAddress,
                        base,
                        UInt32(bytes.count)
                    )
                }
                if status == kIOReturnSuccess {
                    wrote = true
                    break
                }
                usleep(10_000)
            }
            if targetIndex >= 0 { break }
        }
        return wrote
    }
}

/// Click-through software dimming shade per display, strictly capped at 85% opacity so a display never goes black.
@MainActor
final class DisplayShadeOverlay {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]

    func apply(shade rawUnit: Double, to displayID: CGDirectDisplayID, frame: NSRect) {
        let clamped = DisplayDeskHardwarePolicy.clampedShade(rawUnit)
        guard clamped > 0.001 else {
            remove(displayID: displayID)
            return
        }
        let panel = panels[displayID] ?? makePanel(frame: frame)
        panels[displayID] = panel
        panel.setFrame(frame, display: false)
        panel.backgroundColor = NSColor.black.withAlphaComponent(CGFloat(clamped))
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        panel.orderFrontRegardless()
    }

    func remove(displayID: CGDirectDisplayID) {
        if let panel = panels.removeValue(forKey: displayID) {
            panel.orderOut(nil)
            panel.close()
        }
    }

    func clearAll() {
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }

    private func makePanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        return panel
    }
}

/// Drives `DisplayDesk` against real displays: DisplayServices for built-in panels, DDC/CI VCP 0x10 for external
/// monitors, and a click-through software shade overlay (capped at 85%) for extra dimming.
@MainActor
@Observable
final class DisplayDeskController {
    static let shared = DisplayDeskController()

    private(set) var state: DisplayDesk.State = .closed()
    private(set) var lastWriteNote: String?

    @ObservationIgnored private let shadeOverlay = DisplayShadeOverlay()
    @ObservationIgnored private var externalHardwareEstimates: [String: Double] = [:]
    @ObservationIgnored private var ddcWriteGenerations: [CGDirectDisplayID: Int] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var rows: [DisplayDesk.Readout.Row] {
        DisplayDesk.Readout.make(state.panels)
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.shadeOverlay.clearAll() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.open else { return }
                self.refreshDisplays()
            }
        })
    }

    func stop() {
        shadeOverlay.clearAll()
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        state = DisplayDesk.reduce(state, .closed).0
    }

    func open() {
        startObserving()
        refreshDisplays()
        let (next, effects) = DisplayDesk.reduce(state, .opened)
        state = next
        run(effects)
    }

    func refreshDisplays() {
        let facts = Self.readDisplayFacts(externalEstimates: externalHardwareEstimates)
        let (next, effects) = DisplayDesk.reduce(state, .displays(facts))
        state = next
        run(effects)
    }

    func setHardwareBrightness(id: String, unit: Double) {
        if !state.open { open() }
        let clamped = min(1, max(0, unit.isFinite ? unit : 0))
        let (next, effects) = DisplayDesk.reduce(state, .setHardware(id: id, unit: clamped))
        state = next
        run(effects)
    }

    func setShade(id: String, unit: Double) {
        if !state.open { open() }
        let clamped = DisplayDeskHardwarePolicy.clampedShade(unit)
        let (next, effects) = DisplayDesk.reduce(state, .setShade(id: id, unit: clamped))
        state = next
        run(effects)
    }

    /// Steps hardware brightness on the display currently holding the mouse pointer (used when `display.cursorKeys` is on).
    @discardableResult
    func stepCursorDisplay(direction: Int, fine: Bool) -> Double? {
        refreshDisplays()
        let mouse = NSEvent.mouseLocation
        let targetID = DisplayDesk.hit(state.panels, x: mouse.x, y: mouse.y)
            ?? state.panels.first(where: \.main)?.id
        guard let targetID, let panel = state.panels.first(where: { $0.id == targetID }) else { return nil }
        let current = panel.asked ?? panel.reported ?? 0.5
        let next = SystemHUDMath.steppedValue(current, direction: direction, fine: fine)
        setHardwareBrightness(id: targetID, unit: next)
        return next
    }

    private func run(_ effects: [DisplayDesk.Effect]) {
        for effect in effects {
            switch effect {
            case .writeHardware(let id, let unit):
                guard let displayID = UInt32(id) else { continue }
                let builtIn = CGDisplayIsBuiltin(displayID) != 0
                if builtIn {
                    let ok = DisplayBrightness.set(unit, on: displayID)
                    lastWriteNote = ok ? nil : "Built-in brightness write was refused."
                } else {
                    externalHardwareEstimates[id] = unit
                    let externalIndex = externalOrderIndex(for: displayID)
                    let generation = (ddcWriteGenerations[displayID] ?? 0) &+ 1
                    ddcWriteGenerations[displayID] = generation
                    Task.detached(priority: .userInitiated) { [weak self] in
                        let ok = ExternalDisplayDDC.setBrightness(unit, targetIndex: externalIndex)
                        await MainActor.run {
                            guard let self, self.ddcWriteGenerations[displayID] == generation else { return }
                            if !ok {
                                let fallbackShade = DisplayDeskHardwarePolicy.clampedShade(1.0 - unit)
                                if let screen = self.screen(for: displayID) {
                                    self.shadeOverlay.apply(shade: fallbackShade, to: displayID, frame: screen.frame)
                                }
                                self.lastWriteNote = "DDC/CI unavailable on this display; using software shade."
                            } else {
                                self.lastWriteNote = nil
                            }
                        }
                    }
                }
            case .writeShade(let id, let unit):
                guard let displayID = UInt32(id), let screen = screen(for: displayID) else { continue }
                shadeOverlay.apply(shade: unit, to: displayID, frame: screen.frame)
            }
        }
    }

    private func externalOrderIndex(for targetID: CGDirectDisplayID) -> Int {
        let externals = NSScreen.screens.compactMap { screen -> CGDirectDisplayID? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayIsBuiltin(id) == 0 else { return nil }
            return id
        }
        return externals.firstIndex(of: targetID) ?? 0
    }

    private func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
        }
    }

    private static func readDisplayFacts(externalEstimates: [String: Double]) -> [DisplayDesk.Fact] {
        let mainID = CGMainDisplayID()
        return NSScreen.screens.compactMap { screen -> DisplayDesk.Fact? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let key = String(id)
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let level = builtIn ? DisplayBrightness.level(of: id) : (DisplayBrightness.level(of: id) ?? externalEstimates[key])
            let frame = DisplayDesk.Frame(
                x: Double(screen.frame.origin.x),
                y: Double(screen.frame.origin.y),
                width: Double(screen.frame.size.width),
                height: Double(screen.frame.size.height)
            )
            return DisplayDesk.Fact(
                id: key,
                name: screen.localizedName,
                frame: frame,
                builtIn: builtIn,
                main: id == mainID,
                hardware: level
            )
        }
    }
}

/// Compact display controls card for Settings > Appearance > Screen and Notch popover.
struct DisplayDeskControlsCard: View {
    private var desk: DisplayDeskController { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(desk.state.panels) { panel in
                let level = panel.asked ?? panel.reported ?? 0.5
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(panel.name)
                            .font(TopBarStyle.label(11.5, .semibold))
                            .foregroundStyle(Theme.cloudPrimary)
                        if panel.main {
                            Text("Main")
                                .font(TopBarStyle.label(9.5, .semibold))
                                .foregroundStyle(Theme.cloudQuiet)
                        }
                        Spacer()
                        Text("\(Int((level * 100).rounded()))%")
                            .font(TopBarStyle.label(11).monospacedDigit())
                            .foregroundStyle(Theme.cloudSecondary)
                    }
                    Slider(
                        value: Binding(
                            get: { level },
                            set: { desk.setHardwareBrightness(id: panel.id, unit: $0) }
                        ),
                        in: 0...1
                    )
                    .accessibilityLabel("Hardware brightness for \(panel.name)")
                    HStack {
                        Text("Software shade")
                            .font(TopBarStyle.label(10))
                            .foregroundStyle(Theme.cloudQuiet)
                        Spacer()
                        Text("\(Int((panel.shade * 100).rounded()))%")
                            .font(TopBarStyle.label(10).monospacedDigit())
                            .foregroundStyle(Theme.cloudQuiet)
                    }
                    Slider(
                        value: Binding(
                            get: { panel.shade },
                            set: { desk.setShade(id: panel.id, unit: $0) }
                        ),
                        in: 0...DisplayDeskHardwarePolicy.maxShadeAlpha
                    )
                    .accessibilityLabel("Extra software dimming for \(panel.name)")
                }
            }
            if let note = desk.lastWriteNote {
                Text(note)
                    .font(TopBarStyle.label(10))
                    .foregroundStyle(Theme.cloudSecondary)
            }
        }
        .onAppear {
            if !TopBarStyle.isSnapshot { desk.open() }
        }
    }
}
