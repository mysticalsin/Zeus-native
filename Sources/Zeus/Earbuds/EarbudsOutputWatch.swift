import CoreAudio
import Foundation
import IOKit
import ZeusCore

/// Notices when the Mac's default output becomes a Bluetooth device, leaves one, or reports updated battery levels.
/// The first look is remembered and not announced as a cue, while still publishing current battery levels for the top bar.
/// Reads battery percentages from IORegistry (`AppleDeviceManagementHIDEventService`) without prompting for Bluetooth permission.
@MainActor
final class EarbudsOutputWatch {
    var present: (EarbudsCueFacts, String, Bool) -> Void = { _, _, _ in }
    var presentLevels: (EarbudsCueFacts, String) -> Void = { _, _ in }
    var onStatus: (EarbudsCueFacts?) -> Void = { _ in }

    private var primed = false
    private var polling = false
    private var last = Snapshot(id: 0, name: "Earbuds", bluetooth: false)
    private var batteryBook = BatteryBook()
    private var batteryDeviceToken = ""

    /// The output Zeus would treat as earbuds right now. `seen` is false when the device cannot be read.
    static func currentLink() -> CurrentLink {
        let snap = read()
        return CurrentLink(seen: snap.id != 0, connected: snap.bluetooth, name: snap.name)
    }

    struct CurrentLink: Equatable {
        var seen: Bool
        var connected: Bool
        var name: String
    }

    struct Snapshot: Equatable, Sendable {
        var id: AudioDeviceID
        var name: String
        var bluetooth: Bool
        var parts: [EarbudsPartReading] = []
        var token: String { id == 0 ? "" : "output-\(id)" }
    }

    func poll() {
        guard !polling else { return }
        polling = true
        Task.detached(priority: .utility) { [weak self] in
            let snap = Self.read()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.polling = false
                self.poll(snap)
            }
        }
    }

    func poll(_ snap: Snapshot) {
        // Transient CoreAudio failures return device id 0. Keep the previous route so sleep/wake
        // or device teardown does not announce a false disconnect followed by a false reconnect.
        guard snap.id != 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let merged = mergeBattery(for: snap, now: now)
        let previous = last
        last = merged
        guard primed else {
            primed = true
            onStatus(merged.bluetooth ? EarbudsCueFacts(name: merged.name, connected: true, parts: merged.parts) : nil)
            return
        }
        if merged.bluetooth, merged.id != previous.id {
            let facts = EarbudsCueFacts(name: merged.name, connected: true, parts: merged.parts)
            onStatus(facts)
            present(facts, merged.token, true)
        } else if previous.bluetooth, !merged.bluetooth {
            batteryBook = BatteryBook()
            batteryDeviceToken = ""
            onStatus(nil)
            present(EarbudsCueFacts(name: previous.name, connected: false), previous.token, true)
        } else if merged.bluetooth, merged.parts != previous.parts {
            let facts = EarbudsCueFacts(name: merged.name, connected: true, parts: merged.parts)
            onStatus(facts)
            if !merged.parts.isEmpty {
                presentLevels(facts, merged.token)
            }
        }
    }

    private func mergeBattery(for snap: Snapshot, now: Double) -> Snapshot {
        guard snap.bluetooth else { return snap }
        if batteryDeviceToken != snap.token {
            batteryBook = BatteryBook()
            batteryDeviceToken = snap.token
        }
        var raw: [EarbudsPart: Int?] = [:]
        for reading in snap.parts {
            switch reading.level {
            case .fresh(let value), .lastKnown(let value): raw[reading.part] = value
            case .unknown: break
            }
        }
        if !raw.isEmpty {
            batteryBook.merge(raw, now: now)
        }
        var answered = Set<EarbudsPart>()
        for part in EarbudsPart.allCases {
            if batteryBook.level(part, now: now) != .unknown {
                answered.insert(part)
            }
        }
        let layout = EarbudsParts.layout(answering: answered)
        let resolved: [EarbudsPartReading] = layout.compactMap { part in
            switch batteryBook.level(part, now: now) {
            case .fresh(let n): return EarbudsPartReading(part: part, level: .fresh(n))
            case .lastKnown(let n): return EarbudsPartReading(part: part, level: .lastKnown(n))
            case .unknown: return nil
            }
        }
        var updated = snap
        updated.parts = resolved
        return updated
    }

    private nonisolated static func read() -> Snapshot {
        let id = defaultOutput()
        let name = deviceName(id) ?? "Earbuds"
        let bluetooth = id != 0 && isBluetooth(id)
        let parts = bluetooth ? readIORegistryBattery(deviceUID: deviceUID(id) ?? "", deviceName: name) : []
        return Snapshot(id: id, name: name, bluetooth: bluetooth, parts: parts)
    }

    /// Reads Bluetooth headset/earbuds battery levels exposed by macOS in IORegistry without triggering Bluetooth consent.
    private nonisolated static func readIORegistryBattery(deviceUID: String, deviceName: String) -> [EarbudsPartReading] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService") else { return [] }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var fallback: [EarbudsPartReading] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dict = propsRef?.takeRetainedValue() as? [String: Any] else { continue }
            let product = (dict["Product"] as? String) ?? ""
            let address = (dict["DeviceAddress"] as? String) ?? ""
            let parts = extractParts(from: dict)
            guard !parts.isEmpty else { continue }
            if EarbudsMatch.same(id: address, name: product, outputUID: deviceUID, outputName: deviceName) {
                return parts
            }
            if fallback.isEmpty, isAudioBatteryCandidate(dict) {
                fallback = parts
            }
        }
        return fallback
    }

    private nonisolated static func extractParts(from dict: [String: Any]) -> [EarbudsPartReading] {
        let left = BatteryReading.valid(dict["BatteryPercentLeft"] as? Int)
        let right = BatteryReading.valid(dict["BatteryPercentRight"] as? Int)
        let budCase = BatteryReading.valid(dict["BatteryPercentCase"] as? Int)
        let single = BatteryReading.valid((dict["BatteryPercentSingle"] as? Int) ?? (dict["BatteryPercent"] as? Int))

        var out: [EarbudsPartReading] = []
        if left != nil || right != nil {
            if let left { out.append(EarbudsPartReading(part: .left, level: .fresh(left))) }
            if let right { out.append(EarbudsPartReading(part: .right, level: .fresh(right))) }
            if let budCase { out.append(EarbudsPartReading(part: .case, level: .fresh(budCase))) }
            return out
        }
        if let single {
            out.append(EarbudsPartReading(part: .single, level: .fresh(single)))
        }
        return out
    }

    private nonisolated static func isAudioBatteryCandidate(_ dict: [String: Any]) -> Bool {
        if dict["BatteryPercentLeft"] != nil || dict["BatteryPercentRight"] != nil || dict["BatteryPercentCase"] != nil {
            return true
        }
        let product = ((dict["Product"] as? String) ?? "").lowercased()
        return product.contains("airpod") || product.contains("beats") || product.contains("earbud") || product.contains("headphone")
    }

    private nonisolated static func defaultOutput() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return 0 }
        return id
    }

    private nonisolated static func isBluetooth(_ id: AudioDeviceID) -> Bool {
        let transport = integer(id, kAudioDevicePropertyTransportType)
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private nonisolated static func deviceName(_ id: AudioDeviceID) -> String? {
        stringProperty(id, kAudioObjectPropertyName)
    }

    private nonisolated static func deviceUID(_ id: AudioDeviceID) -> String? {
        stringProperty(id, kAudioDevicePropertyDeviceUID)
    }

    private nonisolated static func stringProperty(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        guard id != 0 else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        let name = value.takeRetainedValue() as String
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private nonisolated static func integer(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }
}
