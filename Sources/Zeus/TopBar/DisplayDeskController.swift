import AppKit
import CoreGraphics
import IOKit
import Metal
import Observation
import QuartzCore
import SwiftUI
import ZeusCore

/// Dynamic Apple Silicon DDC/CI writer via `IOAVService` (VCP 0x10 brightness, VCP 0x62 audio volume,
/// VCP 0x8D audio mute; no private headers required).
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

    nonisolated static func setBrightness(_ unit: Double, targetIndex: Int = 0) -> Bool {
        sendPacket(DisplayDeskHardwarePolicy.ddcSetBrightnessPacket(unit: unit), targetIndex: targetIndex)
    }

    nonisolated static func setAudioVolume(_ unit: Double, targetIndex: Int = 0) -> Bool {
        sendPacket(DisplayDeskHardwarePolicy.ddcSetAudioVolumePacket(unit: unit), targetIndex: targetIndex)
    }

    nonisolated static func setAudioMute(_ muted: Bool, targetIndex: Int = 0) -> Bool {
        sendPacket(DisplayDeskHardwarePolicy.ddcSetAudioMutePacket(muted: muted), targetIndex: targetIndex)
    }

    /// Sends one encoded DDC/CI VCP packet to external Apple Silicon `DCPAVServiceProxy` over I2C.
    nonisolated static func sendPacket(_ packetBytes: [UInt8], targetIndex: Int = 0) -> Bool {
        guard let createWithService, let writeI2C, !packetBytes.isEmpty else { return false }
        guard let matching = IOServiceMatching("DCPAVServiceProxy") else { return false }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }

        var packet = packetBytes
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
        panel.ignoresMouseEvents = OverlayClickThrough.ignoresMouseEvents(capturingMouse: false)
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        return panel
    }
}

/// Public Metal EDR headroom reference surface (`CAMetalLayer.wantsExtendedDynamicRangeContent`)
/// that unlocks extra brightness headroom on Liquid Retina XDR panels while automatically dropping
/// back to SDR on thermal stress, sleep, or when turned off.
@MainActor
final class DisplayXDRHeadroomOverlay {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]

    func sync(enabled: Bool) {
        let thermalState = ProcessInfo.processInfo.thermalState
        let thermalHot = thermalState == .serious || thermalState == .critical
        guard enabled, !thermalHot, !TopBarStyle.isSnapshot, let device = MTLCreateSystemDefaultDevice() else {
            clearAll()
            return
        }
        var activeIDs = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let potential = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
            let headroom = DisplayDeskHardwarePolicy.safeXDRHeadroom(
                enabled: enabled,
                maxPotentialEDR: potential,
                thermalSeriousOrCritical: thermalHot
            )
            guard headroom > 1.05 else {
                remove(displayID: displayID)
                continue
            }
            activeIDs.insert(displayID)
            let rect = NSRect(x: screen.frame.minX, y: screen.frame.maxY - 2, width: 2, height: 2)
            let panel = panels[displayID] ?? makePanel(frame: rect, device: device)
            panels[displayID] = panel
            panel.setFrame(rect, display: false)
            renderEDRPixel(panel: panel, device: device, headroom: headroom)
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
            panel.orderFrontRegardless()
        }
        for existingID in Array(panels.keys) where !activeIDs.contains(existingID) {
            remove(displayID: existingID)
        }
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

    private func makePanel(frame: NSRect, device: MTLDevice) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = OverlayClickThrough.ignoresMouseEvents(capturingMouse: false)
        panel.hidesOnDeactivate = false
        panel.alphaValue = 0.01
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        let metalLayer = CAMetalLayer()
        metalLayer.device = device
        metalLayer.pixelFormat = .rgba16Float
        metalLayer.wantsExtendedDynamicRangeContent = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        metalLayer.framebufferOnly = false
        metalLayer.drawableSize = CGSize(width: 2, height: 2)
        view.layer = metalLayer
        panel.contentView = view
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        return panel
    }

    private func renderEDRPixel(panel: NSPanel, device: MTLDevice, headroom: Double) {
        guard let metalLayer = panel.contentView?.layer as? CAMetalLayer,
              let drawable = metalLayer.nextDrawable(),
              let queue = device.makeCommandQueue(),
              let commandBuffer = queue.makeCommandBuffer() else { return }
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = drawable.texture
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: headroom, green: headroom, blue: headroom, alpha: 1.0)
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) {
            encoder.endEncoding()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

/// Drives `DisplayDesk` against real displays: DisplayServices for built-in panels, DDC/CI VCP 0x10
/// brightness + VCP 0x62/0x8D audio volume/mute for external monitors, custom EDID monitor names,
/// half-step brightness, click-through software dimming shade (capped at 85%), and opt-in XDR extra brightness.
@MainActor
@Observable
final class DisplayDeskController {
    static let shared = DisplayDeskController()
    private static let customNamesKey = "display.customNames.v1"

    private(set) var state: DisplayDesk.State = .closed()
    private(set) var lastWriteNote: String?
    private(set) var externalAudioVolume: [String: Double] = [:]
    private(set) var externalAudioMuted: [String: Bool] = [:]
    private(set) var customNames: [String: String] = [:]

    @ObservationIgnored private let shadeOverlay = DisplayShadeOverlay()
    @ObservationIgnored private let xdrOverlay = DisplayXDRHeadroomOverlay()
    @ObservationIgnored private var externalHardwareEstimates: [String: Double] = [:]
    @ObservationIgnored private var ddcWriteGenerations: [CGDirectDisplayID: Int] = [:]
    @ObservationIgnored private var ddcAudioGenerations: [CGDirectDisplayID: Int] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        if !TopBarStyle.isSnapshot,
           let saved = UserDefaults.standard.dictionary(forKey: Self.customNamesKey) as? [String: String] {
            customNames = saved
        }
    }

    var rows: [DisplayDesk.Readout.Row] {
        DisplayDesk.Readout.make(state.panels)
    }

    func syncXDR() {
        let enabled = !TopBarStyle.isSnapshot && !StartupPolicy.current.isQA
            && SettingsStore.shared.bool(DisplayDeskHardwarePolicy.xdrHeadroomSettingID)
        if enabled { startObserving() }
        xdrOverlay.sync(enabled: enabled)
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shadeOverlay.clearAll()
                self?.xdrOverlay.clearAll()
            }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncXDR() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.state.open { self.refreshDisplays() }
                self.syncXDR()
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncXDR() }
        })
    }

    func stop() {
        ddcWriteGenerations.removeAll()
        ddcAudioGenerations.removeAll()
        shadeOverlay.clearAll()
        xdrOverlay.clearAll()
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
        let facts = Self.readDisplayFacts(externalEstimates: externalHardwareEstimates, customNames: customNames)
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

    /// Writes external monitor speaker volume over DDC/CI VCP 0x62 with coalesced generation guard.
    func setExternalAudioVolume(id: String, unit: Double) {
        guard let displayID = UInt32(id), CGDisplayIsBuiltin(displayID) == 0 else { return }
        let clamped = min(1, max(0, unit.isFinite ? unit : 0))
        externalAudioVolume[id] = clamped
        let externalIndex = externalOrderIndex(for: displayID)
        let generation = (ddcAudioGenerations[displayID] ?? 0) &+ 1
        ddcAudioGenerations[displayID] = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard let self, self.ddcAudioGenerations[displayID] == generation else { return }
            _ = await Task.detached(priority: .userInitiated) {
                ExternalDisplayDDC.setAudioVolume(clamped, targetIndex: externalIndex)
            }.value
        }
    }

    /// Toggles external monitor speaker mute over DDC/CI VCP 0x8D.
    func toggleExternalAudioMute(id: String) {
        guard let displayID = UInt32(id), CGDisplayIsBuiltin(displayID) == 0 else { return }
        let nextMuted = !(externalAudioMuted[id] ?? false)
        externalAudioMuted[id] = nextMuted
        let externalIndex = externalOrderIndex(for: displayID)
        let generation = (ddcAudioGenerations[displayID] ?? 0) &+ 1
        ddcAudioGenerations[displayID] = generation
        Task { @MainActor [weak self] in
            guard let self, self.ddcAudioGenerations[displayID] == generation else { return }
            _ = await Task.detached(priority: .userInitiated) {
                ExternalDisplayDDC.setAudioMute(nextMuted, targetIndex: externalIndex)
            }.value
        }
    }

    /// Persists a user-chosen display name keyed by EDID vendor+model+serial.
    func setCustomName(_ name: String, for displayIDString: String) {
        guard let displayID = UInt32(displayIDString) else { return }
        let key = Self.edidKey(for: displayID)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            customNames.removeValue(forKey: key)
        } else {
            customNames[key] = trimmed
        }
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(customNames, forKey: Self.customNamesKey)
        }
        refreshDisplays()
    }

    func customName(for displayIDString: String) -> String {
        guard let displayID = UInt32(displayIDString) else { return "" }
        return customNames[Self.edidKey(for: displayID)] ?? ""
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
        let halfStep = fine || SettingsStore.shared.bool(DisplayDeskHardwarePolicy.halfStepBrightnessSettingID)
        let next = SystemHUDMath.steppedValue(current, direction: direction, fine: halfStep)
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
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 35_000_000)
                        guard let self, self.ddcWriteGenerations[displayID] == generation else { return }
                        let ok = await Task.detached(priority: .userInitiated) {
                            ExternalDisplayDDC.setBrightness(unit, targetIndex: externalIndex)
                        }.value
                        guard self.ddcWriteGenerations[displayID] == generation else { return }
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

    private static func edidKey(for displayID: CGDirectDisplayID) -> String {
        DisplayDeskHardwarePolicy.edidKey(
            vendor: CGDisplayVendorNumber(displayID),
            model: CGDisplayModelNumber(displayID),
            serial: CGDisplaySerialNumber(displayID),
            fallbackID: String(displayID)
        )
    }

    private static func readDisplayFacts(
        externalEstimates: [String: Double],
        customNames: [String: String]
    ) -> [DisplayDesk.Fact] {
        let mainID = CGMainDisplayID()
        return NSScreen.screens.compactMap { screen -> DisplayDesk.Fact? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let key = String(id)
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let level = builtIn ? DisplayBrightness.level(of: id) : (DisplayBrightness.level(of: id) ?? externalEstimates[key])
            let custom = customNames[edidKey(for: id)]
            let frame = DisplayDesk.Frame(
                x: Double(screen.frame.origin.x),
                y: Double(screen.frame.origin.y),
                width: Double(screen.frame.size.width),
                height: Double(screen.frame.size.height)
            )
            return DisplayDesk.Fact(
                id: key,
                name: (custom?.isEmpty == false ? custom! : screen.localizedName),
                frame: frame,
                builtIn: builtIn,
                main: id == mainID,
                hardware: level
            )
        }
    }
}

/// Compact display controls card for Settings > Utilities and Notch popover.
struct DisplayDeskControlsCard: View {
    private var desk: DisplayDeskController { .shared }
    @State private var renamingID: String?
    @State private var renameDraft: String = ""
    @FocusState private var renameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(desk.state.panels) { panel in
                let level = panel.asked ?? panel.reported ?? 0.5
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if renamingID == panel.id {
                            TextField("Display name", text: $renameDraft)
                                .textFieldStyle(.roundedBorder)
                                .snapshotSafeText(renameDraft, placeholder: "Display name")
                                .focused($renameFocused)
                                .onSubmit {
                                    desk.setCustomName(renameDraft, for: panel.id)
                                    renamingID = nil
                                }
                                .onExitCommand { renamingID = nil }
                                .frame(width: 150)
                            Button("Save") {
                                desk.setCustomName(renameDraft, for: panel.id)
                                renamingID = nil
                            }
                            .buttonStyle(GSButtonStyle())
                            Button("Cancel") { renamingID = nil }
                                .buttonStyle(GSButtonStyle())
                        } else {
                            Text(panel.name)
                                .font(TopBarStyle.label(11.5, .semibold))
                                .foregroundStyle(GS.text)
                            if panel.main {
                                Text("Main")
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(GS.secondary)
                            }
                            Button {
                                renameDraft = desk.customName(for: panel.id).isEmpty ? panel.name : desk.customName(for: panel.id)
                                renamingID = panel.id
                                renameFocused = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(GS.secondary)
                                    .frame(width: 24, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Rename \(panel.name)")
                        }
                        Spacer()
                        Text("\(Int((level * 100).rounded()))%")
                            .font(TopBarStyle.label(11).monospacedDigit())
                            .foregroundStyle(GS.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { level },
                            set: { desk.setHardwareBrightness(id: panel.id, unit: $0) }
                        ),
                        in: 0...1
                    )
                    .snapshotSafeSlider(value: level, in: 0...1)
                    .accessibilityLabel("Hardware brightness for \(panel.name)")

                    if !panel.builtIn {
                        let vol = desk.externalAudioVolume[panel.id] ?? 0.5
                        let muted = desk.externalAudioMuted[panel.id] ?? false
                        HStack(spacing: 6) {
                            Text("Monitor speakers (DDC)")
                                .font(TopBarStyle.label(10))
                                .foregroundStyle(GS.secondary)
                            Spacer()
                            Button(muted ? "Unmute" : "Mute") {
                                desk.toggleExternalAudioMute(id: panel.id)
                            }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel(muted ? "Unmute \(panel.name) speakers" : "Mute \(panel.name) speakers")
                            Text("\(Int((vol * 100).rounded()))%")
                                .font(TopBarStyle.label(10).monospacedDigit())
                                .foregroundStyle(GS.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { vol },
                                set: { desk.setExternalAudioVolume(id: panel.id, unit: $0) }
                            ),
                            in: 0...1
                        )
                        .snapshotSafeSlider(value: vol, in: 0...1)
                        .accessibilityLabel("External monitor speaker volume for \(panel.name)")
                    }

                    HStack {
                        Text("Software shade")
                            .font(TopBarStyle.label(10))
                            .foregroundStyle(GS.secondary)
                        Spacer()
                        Text("\(Int((panel.shade * 100).rounded()))%")
                            .font(TopBarStyle.label(10).monospacedDigit())
                            .foregroundStyle(GS.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { panel.shade },
                            set: { desk.setShade(id: panel.id, unit: $0) }
                        ),
                        in: 0...DisplayDeskHardwarePolicy.maxShadeAlpha
                    )
                    .snapshotSafeSlider(value: panel.shade, in: 0...DisplayDeskHardwarePolicy.maxShadeAlpha)
                    .accessibilityLabel("Extra software dimming for \(panel.name)")
                }
            }
            if let note = desk.lastWriteNote {
                Text(note)
                    .font(TopBarStyle.label(10))
                    .foregroundStyle(GS.secondary)
            }
        }
        .onAppear {
            if !TopBarStyle.isSnapshot { desk.open() }
        }
    }
}
