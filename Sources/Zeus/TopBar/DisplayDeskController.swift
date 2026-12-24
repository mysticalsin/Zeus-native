import AppKit
import CoreGraphics
import IOKit
import Metal
import Observation
import QuartzCore
import SwiftUI
import ZeusCore

/// Dynamic Apple Silicon DDC/CI reader and writer via `IOAVService` (VCP 0x10 brightness,
/// VCP 0x62 audio volume, VCP 0x8D audio mute; no private headers required).
enum ExternalDisplayDDC {
    private typealias CreateWithService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias WriteI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias ReadI2C = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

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

    private static let readI2C: ReadI2C? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let symbol = dlsym(handle, "IOAVServiceReadI2C") else { return nil }
        return unsafeBitCast(symbol, to: ReadI2C.self)
    }()

    nonisolated static func setBrightness(
        _ unit: Double,
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> Bool {
        sendPacket(
            DisplayDeskHardwarePolicy.ddcSetBrightnessPacket(unit: unit),
            targetIndex: targetIndex,
            vendorID: vendorID,
            modelID: modelID
        )
    }

    nonisolated static func setAudioVolume(
        _ unit: Double,
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> Bool {
        sendPacket(
            DisplayDeskHardwarePolicy.ddcSetAudioVolumePacket(unit: unit),
            targetIndex: targetIndex,
            vendorID: vendorID,
            modelID: modelID
        )
    }

    nonisolated static func setAudioMute(
        _ muted: Bool,
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> Bool {
        sendPacket(
            DisplayDeskHardwarePolicy.ddcSetAudioMutePacket(muted: muted),
            targetIndex: targetIndex,
            vendorID: vendorID,
            modelID: modelID
        )
    }

    nonisolated static func readBrightness(
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> Double? {
        readVCP(
            DisplayDeskHardwarePolicy.vcpBrightness,
            targetIndex: targetIndex,
            vendorID: vendorID,
            modelID: modelID
        )?.normalizedUnit
    }

    /// Reads one DDC/CI VCP register over I2C (`IOAVServiceWriteI2C` request + `IOAVServiceReadI2C` 12-byte reply).
    nonisolated static func readVCP(
        _ vcp: UInt8,
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> DisplayDeskHardwarePolicy.DDCVCPReading? {
        guard let writeI2C, let readI2C,
              let avService = resolveService(targetIndex: targetIndex, vendorID: vendorID, modelID: modelID) else {
            return nil
        }
        var request = DisplayDeskHardwarePolicy.ddcGetVCPPacket(vcp: vcp)
        for _ in 0..<2 {
            let writeStatus = request.withUnsafeMutableBytes { bytes -> IOReturn in
                guard let base = bytes.baseAddress else { return kIOReturnBadArgument }
                return writeI2C(
                    avService,
                    DisplayDeskHardwarePolicy.ddcChipAddress,
                    DisplayDeskHardwarePolicy.ddcDataAddress,
                    base,
                    UInt32(bytes.count)
                )
            }
            guard writeStatus == kIOReturnSuccess else {
                usleep(15_000)
                continue
            }
            // MCCS 2.2a requires ~40 ms turnaround between Get VCP request and reply read.
            usleep(45_000)
            var reply = [UInt8](repeating: 0, count: 12)
            let readStatus = reply.withUnsafeMutableBytes { bytes -> IOReturn in
                guard let base = bytes.baseAddress else { return kIOReturnBadArgument }
                return readI2C(
                    avService,
                    DisplayDeskHardwarePolicy.ddcChipAddress,
                    0,
                    base,
                    UInt32(bytes.count)
                )
            }
            if readStatus == kIOReturnSuccess,
               let parsed = DisplayDeskHardwarePolicy.parseDDCGetVCPReply(reply, expectedVCP: vcp) {
                return parsed
            }
            usleep(20_000)
        }
        return nil
    }

    /// Sends one encoded DDC/CI VCP packet to external Apple Silicon `DCPAVServiceProxy` over I2C.
    nonisolated static func sendPacket(
        _ packetBytes: [UInt8],
        targetIndex: Int = 0,
        vendorID: UInt32? = nil,
        modelID: UInt32? = nil
    ) -> Bool {
        guard let writeI2C, !packetBytes.isEmpty,
              let avService = resolveService(targetIndex: targetIndex, vendorID: vendorID, modelID: modelID) else {
            return false
        }
        var packet = packetBytes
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
                return true
            }
            usleep(10_000)
        }
        return false
    }

    /// Resolves an external `DCPAVServiceProxy` matching EDID vendor/model when available, falling back to `targetIndex`.
    nonisolated private static func resolveService(
        targetIndex: Int,
        vendorID: UInt32?,
        modelID: UInt32?
    ) -> CFTypeRef? {
        guard let createWithService, let matching = IOServiceMatching("DCPAVServiceProxy") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var fallbackByIndex: CFTypeRef?
        var matches: [Int: CFTypeRef] = [:]
        var externalIndex = 0
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            let location = IORegistryEntryCreateCFProperty(service, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            if location == "Embedded" { continue }
            defer { externalIndex += 1 }

            if let vendorID, let modelID, vendorID != 0 || modelID != 0,
               serviceMatchesDisplay(service: service, vendorID: vendorID, modelID: modelID) {
                if let av = createWithService(kCFAllocatorDefault, service)?.takeRetainedValue() {
                    matches[externalIndex] = av
                }
            }
            if fallbackByIndex == nil, (targetIndex < 0 || externalIndex == targetIndex) {
                fallbackByIndex = createWithService(kCFAllocatorDefault, service)?.takeRetainedValue()
            }
        }
        // Identical monitors all match, so the screen's own position among them decides.
        if let pick = DisplayPickPolicy.pick(matching: matches.keys.sorted(), targetIndex: targetIndex) {
            return matches[pick]
        }
        return fallbackByIndex
    }

    nonisolated private static func serviceMatchesDisplay(service: io_service_t, vendorID: UInt32, modelID: UInt32) -> Bool {
        // Walk up one or two parents on Apple Silicon IORegistry (`AppleCLCD2` / `IOMobileFramebufferShim`) for DisplayAttributes.
        var candidate: io_registry_entry_t = service
        IOObjectRetain(candidate)
        defer { IOObjectRelease(candidate) }

        for _ in 0..<4 {
            if let attrs = IORegistryEntryCreateCFProperty(candidate, "DisplayAttributes" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let product = attrs["ProductAttributes"] as? [String: Any] {
                let legVendor = (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value
                let prodID = (product["ProductID"] as? NSNumber)?.uint32Value
                if let legVendor, let prodID, legVendor == vendorID && prodID == modelID {
                    return true
                }
            }
            if let edidData = IORegistryEntryCreateCFProperty(candidate, "EDID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
               edidData.count >= 12 {
                let bytes = [UInt8](edidData)
                let edidVendor = (UInt32(bytes[8]) << 8) | UInt32(bytes[9])
                let edidModel = UInt32(bytes[10]) | (UInt32(bytes[11]) << 8)
                if edidVendor == vendorID && edidModel == modelID {
                    return true
                }
            }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(candidate, kIOServicePlane, &parent) == KERN_SUCCESS, parent != 0 else {
                break
            }
            IOObjectRelease(candidate)
            candidate = parent
        }
        return false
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

    /// Removes shades left over from displays that are no longer there.
    func prune(online: [CGDirectDisplayID]) {
        DisplayPickPolicy.stale(shaded: Array(panels.keys), online: online).forEach { remove(displayID: $0) }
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
        ZeusWindowSharing.applyCurrent(to: panel)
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

/// Public Metal EDR headroom reference surface (`CAMetalLayer.wantsExtendedDynamicRangeContent`)
/// that unlocks extra brightness headroom on Liquid Retina XDR panels while automatically dropping
/// back to SDR on thermal stress, sleep, or when turned off.
@MainActor
final class DisplayXDRHeadroomOverlay {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private(set) var activeHeadroom: Double = 1.0

    func sync(enabled: Bool, requestedBoost: Double = 1.75) {
        let thermalState = ProcessInfo.processInfo.thermalState
        let thermalHot = thermalState == .serious || thermalState == .critical
        guard enabled, !thermalHot, !TopBarStyle.isSnapshot, let device = MTLCreateSystemDefaultDevice() else {
            clearAll()
            return
        }
        var activeIDs = Set<CGDirectDisplayID>()
        var peakHeadroom = 1.0
        for screen in NSScreen.screens {
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let potential = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
            let headroom = DisplayDeskHardwarePolicy.safeXDRHeadroom(
                enabled: enabled,
                maxPotentialEDR: potential,
                thermalSeriousOrCritical: thermalHot,
                requestedBoost: requestedBoost
            )
            guard headroom > 1.05 else {
                remove(displayID: displayID)
                continue
            }
            activeIDs.insert(displayID)
            peakHeadroom = max(peakHeadroom, headroom)
            let rect = screen.frame
            let panel = panels[displayID] ?? makePanel(frame: rect, device: device)
            panels[displayID] = panel
            panel.setFrame(rect, display: false)
            renderEDRSurface(panel: panel, device: device, headroom: headroom)
            ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
            panel.orderFrontRegardless()
        }
        for existingID in Array(panels.keys) where !activeIDs.contains(existingID) {
            remove(displayID: existingID)
        }
        activeHeadroom = peakHeadroom
    }

    func remove(displayID: CGDirectDisplayID) {
        if let panel = panels.removeValue(forKey: displayID) {
            panel.orderOut(nil)
            panel.close()
        }
        if panels.isEmpty { activeHeadroom = 1.0 }
    }

    func clearAll() {
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
        activeHeadroom = 1.0
    }

    private func makePanel(frame: NSRect, device: MTLDevice) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: panel)
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.alphaValue = 1.0
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.autoresizingMask = [.width, .height]
        let metalLayer = CAMetalLayer()
        metalLayer.device = device
        metalLayer.pixelFormat = .rgba16Float
        metalLayer.wantsExtendedDynamicRangeContent = true
        metalLayer.isOpaque = false
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        metalLayer.framebufferOnly = false
        metalLayer.drawableSize = CGSize(width: 64, height: 64)
        view.layer = metalLayer
        panel.contentView = view
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        return panel
    }

    private func renderEDRSurface(panel: NSPanel, device: MTLDevice, headroom: Double) {
        guard let metalLayer = panel.contentView?.layer as? CAMetalLayer,
              let drawable = metalLayer.nextDrawable(),
              let queue = device.makeCommandQueue(),
              let commandBuffer = queue.makeCommandBuffer() else { return }
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = drawable.texture
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        // Low-alpha extended-linear pixel keeps SDR content crisp while signaling WindowServer EDR headroom.
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: headroom, green: headroom, blue: headroom, alpha: 0.004)
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) {
            encoder.endEncoding()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

/// Drives `DisplayDesk` against real displays: DisplayServices for built-in panels, DDC/CI VCP 0x10
/// brightness read/write + VCP 0x62/0x8D audio volume/mute for external monitors, custom EDID monitor names,
/// Full/Half/Quarter brightness steps, click-through software dimming shade (capped at 85%), and opt-in XDR boost.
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
    private(set) var activeXDRHeadroom: Double = 1.0

    @ObservationIgnored private let shadeOverlay = DisplayShadeOverlay()
    @ObservationIgnored private let xdrOverlay = DisplayXDRHeadroomOverlay()
    @ObservationIgnored private var externalHardwareEstimates: [String: Double] = [:]
    @ObservationIgnored private var ddcWriteGenerations: [CGDirectDisplayID: Int] = [:]
    @ObservationIgnored private var ddcAudioGenerations: [CGDirectDisplayID: Int] = [:]
    @ObservationIgnored private var ddcReadGeneration: Int = 0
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

    var hasXDRCapableDisplay: Bool {
        NSScreen.screens.contains {
            Double($0.maximumPotentialExtendedDynamicRangeColorComponentValue) > 1.05
        }
    }

    func syncXDR() {
        let store = SettingsStore.shared
        let enabled = !TopBarStyle.isSnapshot && !StartupPolicy.current.isQA
            && store.bool(DisplayDeskHardwarePolicy.xdrHeadroomSettingID)
        let requestedBoost = DisplayDeskHardwarePolicy.xdrBoostFactor(
            forChoice: store.string(DisplayDeskHardwarePolicy.xdrBoostLevelSettingID)
        )
        if enabled { startObserving() }
        xdrOverlay.sync(enabled: enabled, requestedBoost: requestedBoost)
        activeXDRHeadroom = xdrOverlay.activeHeadroom
    }

    func startObserving() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shadeOverlay.clearAll()
                self?.xdrOverlay.clearAll()
                self?.activeXDRHeadroom = 1.0
            }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncXDR() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.shadeOverlay.prune(online: NSScreen.screens.compactMap {
                    $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                })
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
        ddcReadGeneration &+= 1
        shadeOverlay.clearAll()
        xdrOverlay.clearAll()
        activeXDRHeadroom = 1.0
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
        probeExternalDDCBrightness()
    }

    func refreshDisplays() {
        let facts = Self.readDisplayFacts(externalEstimates: externalHardwareEstimates, customNames: customNames)
        let (next, effects) = DisplayDesk.reduce(state, .displays(facts))
        state = next
        run(effects)
    }

    private func probeExternalDDCBrightness() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        var targets: [(id: String, displayID: CGDirectDisplayID, index: Int, vendorID: UInt32, modelID: UInt32)] = []
        var extIndex = 0
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  CGDisplayIsBuiltin(id) == 0 else { continue }
            let idx = extIndex
            extIndex += 1
            let key = String(id)
            if DisplayBrightness.level(of: id) == nil && externalHardwareEstimates[key] == nil {
                targets.append((
                    id: key,
                    displayID: id,
                    index: idx,
                    vendorID: CGDisplayVendorNumber(id),
                    modelID: CGDisplayModelNumber(id)
                ))
            }
        }
        guard !targets.isEmpty else { return }
        let probeTargets = targets
        ddcReadGeneration &+= 1
        let generation = ddcReadGeneration
        Task { @MainActor [weak self] in
            let readouts = await Task.detached(priority: .utility) { () -> [(String, Double)] in
                var results: [(String, Double)] = []
                for target in probeTargets {
                    if let level = ExternalDisplayDDC.readBrightness(
                        targetIndex: target.index,
                        vendorID: target.vendorID,
                        modelID: target.modelID
                    ) {
                        results.append((target.id, level))
                    }
                }
                return results
            }.value
            guard let self, self.ddcReadGeneration == generation, !readouts.isEmpty else { return }
            var changed = false
            for (id, level) in readouts where self.externalHardwareEstimates[id] == nil {
                self.externalHardwareEstimates[id] = level
                changed = true
            }
            if changed {
                self.refreshDisplays()
            }
        }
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
        let vendorID = CGDisplayVendorNumber(displayID)
        let modelID = CGDisplayModelNumber(displayID)
        let generation = (ddcAudioGenerations[displayID] ?? 0) &+ 1
        ddcAudioGenerations[displayID] = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 35_000_000)
            guard let self, self.ddcAudioGenerations[displayID] == generation else { return }
            _ = await Task.detached(priority: .userInitiated) {
                ExternalDisplayDDC.setAudioVolume(
                    clamped,
                    targetIndex: externalIndex,
                    vendorID: vendorID,
                    modelID: modelID
                )
            }.value
        }
    }

    /// Toggles external monitor speaker mute over DDC/CI VCP 0x8D.
    func toggleExternalAudioMute(id: String) {
        guard let displayID = UInt32(id), CGDisplayIsBuiltin(displayID) == 0 else { return }
        let nextMuted = !(externalAudioMuted[id] ?? false)
        externalAudioMuted[id] = nextMuted
        let externalIndex = externalOrderIndex(for: displayID)
        let vendorID = CGDisplayVendorNumber(displayID)
        let modelID = CGDisplayModelNumber(displayID)
        let generation = (ddcAudioGenerations[displayID] ?? 0) &+ 1
        ddcAudioGenerations[displayID] = generation
        Task { @MainActor [weak self] in
            guard let self, self.ddcAudioGenerations[displayID] == generation else { return }
            _ = await Task.detached(priority: .userInitiated) {
                ExternalDisplayDDC.setAudioMute(
                    nextMuted,
                    targetIndex: externalIndex,
                    vendorID: vendorID,
                    modelID: modelID
                )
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
        let store = SettingsStore.shared
        let baseDelta = DisplayDeskHardwarePolicy.brightnessStepDelta(
            choice: store.string(DisplayDeskHardwarePolicy.brightnessStepSettingID),
            legacyHalfStep: store.bool(DisplayDeskHardwarePolicy.halfStepBrightnessSettingID)
        )
        let stepMag = fine ? min(Double(baseDelta), 1.0 / 64.0) : Double(baseDelta)
        let next = min(1.0, max(0.0, current + (direction >= 0 ? stepMag : -stepMag)))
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
                    let vendorID = CGDisplayVendorNumber(displayID)
                    let modelID = CGDisplayModelNumber(displayID)
                    let generation = (ddcWriteGenerations[displayID] ?? 0) &+ 1
                    ddcWriteGenerations[displayID] = generation
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 35_000_000)
                        guard let self, self.ddcWriteGenerations[displayID] == generation else { return }
                        let ok = await Task.detached(priority: .userInitiated) {
                            ExternalDisplayDDC.setBrightness(
                                unit,
                                targetIndex: externalIndex,
                                vendorID: vendorID,
                                modelID: modelID
                            )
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
    var darkSurface: Bool = false
    private var desk: DisplayDeskController { .shared }
    @State private var renamingID: String?
    @State private var renameDraft: String = ""
    @FocusState private var renameFocused: Bool

    private var primaryInk: Color { darkSurface ? Theme.cloudPrimary : GS.text }
    private var secondaryInk: Color { darkSurface ? Theme.cloudSecondary : GS.secondary }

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
                                .foregroundStyle(primaryInk)
                            if panel.main {
                                Text("Main")
                                    .font(TopBarStyle.label(9.5, .semibold))
                                    .foregroundStyle(secondaryInk)
                            }
                            Button {
                                renameDraft = desk.customName(for: panel.id).isEmpty ? panel.name : desk.customName(for: panel.id)
                                renamingID = panel.id
                                renameFocused = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(secondaryInk)
                                    .frame(width: 24, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Rename \(panel.name)")
                        }
                        Spacer()
                        Text("\(Int((level * 100).rounded()))%")
                            .font(TopBarStyle.label(11).monospacedDigit())
                            .foregroundStyle(secondaryInk)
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
                                .foregroundStyle(secondaryInk)
                            Spacer()
                            Button(muted ? "Unmute" : "Mute") {
                                desk.toggleExternalAudioMute(id: panel.id)
                            }
                            .buttonStyle(GSButtonStyle())
                            .accessibilityLabel(muted ? "Unmute \(panel.name) speakers" : "Mute \(panel.name) speakers")
                            Text("\(Int((vol * 100).rounded()))%")
                                .font(TopBarStyle.label(10).monospacedDigit())
                                .foregroundStyle(secondaryInk)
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
                            .foregroundStyle(secondaryInk)
                        Spacer()
                        Text("\(Int((panel.shade * 100).rounded()))%")
                            .font(TopBarStyle.label(10).monospacedDigit())
                            .foregroundStyle(secondaryInk)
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
                    .foregroundStyle(secondaryInk)
            }
        }
        .onAppear {
            if !TopBarStyle.isSnapshot { desk.open() }
        }
    }
}
