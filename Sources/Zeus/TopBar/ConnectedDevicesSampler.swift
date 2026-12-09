import CoreAudio
import Foundation
import IOKit
import Observation
import ZeusCore

/// Non-prompting IOKit + CoreAudio sampler enumerating connected Bluetooth HID accessories
/// (with battery percentage), USB devices, Thunderbolt devices, and audio peripherals.
///
/// Reads IORegistry (`AppleDeviceManagementHIDEventService`, `IOUSBHostDevice`, `IOThunderboltSwitch`)
/// without invoking CoreBluetooth or triggering Bluetooth permission dialogs.
@MainActor
@Observable
final class ConnectedDevicesSampler {
    static let shared = ConnectedDevicesSampler()

    private(set) var devices: [ConnectedDevicesPolicy.Device] = []
    private(set) var lastUpdated: Date?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var refreshInFlight = false
    @ObservationIgnored private var alertedLowBatteryIDs: Set<String> = []
    @ObservationIgnored private weak var topBar: TopBarModel?

    func start(topBar: TopBarModel?) {
        sync(topBar: topBar)
    }

    func sync(topBar: TopBarModel? = nil) {
        if let topBar { self.topBar = topBar }
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let choice = SettingsStore.shared.string(ConnectedDevicesPolicy.lowBatteryThresholdSettingID)
        let threshold = ConnectedDevicesPolicy.parseThreshold(choice)
        guard threshold > 0 else {
            stop()
            alertedLowBatteryIDs.removeAll()
            return
        }
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { _ in
            MainActor.assumeIsolated {
                ConnectedDevicesSampler.shared.refresh()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        refreshInFlight = false
    }

    func refresh() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA, !refreshInFlight else { return }
        refreshInFlight = true
        Task { @MainActor [weak self] in
            let loaded = await Task.detached(priority: .utility) { () -> [ConnectedDevicesPolicy.Device] in
                Self.enumerateAll()
            }.value
            guard let self else { return }
            self.refreshInFlight = false
            self.devices = loaded
            self.lastUpdated = Date()
            self.evaluateLowBatteryAlerts(loaded)
        }
    }

    private func evaluateLowBatteryAlerts(_ list: [ConnectedDevicesPolicy.Device]) {
        let choice = SettingsStore.shared.string(ConnectedDevicesPolicy.lowBatteryThresholdSettingID)
        let threshold = ConnectedDevicesPolicy.parseThreshold(choice)
        guard threshold > 0 else {
            alertedLowBatteryIDs.removeAll()
            return
        }
        let low = ConnectedDevicesPolicy.lowBatteryDevices(in: list, threshold: threshold)
        let lowIDs = Set(low.map(\.id))
        // Clear devices that charged back above threshold + 5%.
        alertedLowBatteryIDs = alertedLowBatteryIDs.filter { id in
            if lowIDs.contains(id) { return true }
            if let dev = list.first(where: { $0.id == id }), let pct = dev.batteryPercent {
                return pct <= threshold + 5
            }
            return false
        }
        for device in low where !alertedLowBatteryIDs.contains(device.id) {
            alertedLowBatteryIDs.insert(device.id)
            let pct = device.batteryPercent ?? threshold
            let tb = topBar ?? NotchControllerBridge.controller?.topBar
            tb?.show(.hint("\(device.name) battery low (\(pct)%)."))
        }
    }

    private nonisolated static func enumerateAll() -> [ConnectedDevicesPolicy.Device] {
        var found: [ConnectedDevicesPolicy.Device] = []
        var seen = Set<String>()

        for dev in readBluetoothHIDDevices() {
            if seen.insert(dev.id).inserted { found.append(dev) }
        }
        for dev in readThunderboltDevices() {
            if seen.insert(dev.id).inserted { found.append(dev) }
        }
        for dev in readUSBDevices() {
            if seen.insert(dev.id).inserted { found.append(dev) }
        }
        for dev in readAudioDevices() {
            if seen.insert(dev.id).inserted { found.append(dev) }
        }
        return ConnectedDevicesPolicy.sorted(found)
    }

    private nonisolated static func readBluetoothHIDDevices() -> [ConnectedDevicesPolicy.Device] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var out: [ConnectedDevicesPolicy.Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            let name = ((dict["Product"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let address = (dict["DeviceAddress"] as? String) ?? name.lowercased()
            let vendor = dict["Manufacturer"] as? String
            let battery = extractPrimaryBattery(dict)
            out.append(ConnectedDevicesPolicy.Device(
                id: "bt:\(address)",
                name: name,
                kind: .bluetooth,
                vendor: vendor,
                batteryPercent: battery,
                details: battery.map { "\($0)%" } ?? "Bluetooth"
            ))
        }
        return out
    }

    private nonisolated static func extractPrimaryBattery(_ dict: [String: Any]) -> Int? {
        let candidates = [
            dict["BatteryPercent"] as? Int,
            dict["BatteryPercentSingle"] as? Int,
            dict["BatteryPercentLeft"] as? Int,
            dict["BatteryPercentRight"] as? Int,
        ].compactMap { $0 }.filter { (0...100).contains($0) }
        return candidates.min()
    }

    private nonisolated static func readUSBDevices() -> [ConnectedDevicesPolicy.Device] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOUSBHostDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var out: [ConnectedDevicesPolicy.Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            if (dict["Built-In"] as? Bool) == true { continue }
            let rawName = (dict["USB Product Name"] as? String) ?? (dict["kUSBProductString"] as? String) ?? ""
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !name.lowercased().contains("root hub") else { continue }
            let vendor = (dict["USB Vendor Name"] as? String) ?? (dict["kUSBVendorString"] as? String)
            let location = (dict["locationID"] as? Int) ?? name.hashValue
            out.append(ConnectedDevicesPolicy.Device(
                id: "usb:\(location):\(name.lowercased())",
                name: name,
                kind: .usb,
                vendor: vendor,
                batteryPercent: nil,
                details: vendor ?? "USB"
            ))
        }
        return out
    }

    private nonisolated static func readThunderboltDevices() -> [ConnectedDevicesPolicy.Device] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOThunderboltSwitch"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var out: [ConnectedDevicesPolicy.Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            // Skip host router (depth 0 / route string 0).
            if let route = dict["Route String"] as? UInt64, route == 0 { continue }
            let rawName = (dict["Device Model Name"] as? String) ?? ""
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let vendor = dict["Device Vendor Name"] as? String
            let uid = (dict["UID"] as? UInt64).map(String.init) ?? name.lowercased()
            out.append(ConnectedDevicesPolicy.Device(
                id: "tb:\(uid)",
                name: name,
                kind: .thunderbolt,
                vendor: vendor,
                batteryPercent: nil,
                details: vendor ?? "Thunderbolt"
            ))
        }
        return out
    }

    private nonisolated static func readAudioDevices() -> [ConnectedDevicesPolicy.Device] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        var out: [ConnectedDevicesPolicy.Device] = []
        for id in ids {
            var transport: UInt32 = 0
            var tSize = UInt32(MemoryLayout<UInt32>.size)
            var tAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(id, &tAddr, 0, nil, &tSize, &transport) == noErr else { continue }
            // Include external audio peripherals (USB, Bluetooth, AirPlay, DisplayPort/HDMI).
            let externalTransports: Set<UInt32> = [
                kAudioDeviceTransportTypeUSB,
                kAudioDeviceTransportTypeBluetooth,
                kAudioDeviceTransportTypeBluetoothLE,
                kAudioDeviceTransportTypeAirPlay,
                kAudioDeviceTransportTypeHDMI,
                kAudioDeviceTransportTypeDisplayPort,
                kAudioDeviceTransportTypeThunderbolt,
            ]
            guard externalTransports.contains(transport) else { continue }
            var nameRef: Unmanaged<CFString>?
            var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var nAddr = AudioObjectPropertyAddress(
                mSelector: kAudioObjectPropertyName,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(id, &nAddr, 0, nil, &nSize, &nameRef) == noErr,
                  let name = nameRef?.takeRetainedValue() as String?, !name.isEmpty else { continue }
            out.append(ConnectedDevicesPolicy.Device(
                id: "audio:\(id):\(name.lowercased())",
                name: name,
                kind: .audio,
                vendor: nil,
                batteryPercent: nil,
                details: "External audio"
            ))
        }
        return out
    }
}
