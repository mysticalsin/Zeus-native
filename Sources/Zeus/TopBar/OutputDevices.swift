import AppKit
import CoreAudio
import ZeusCore

/// The Mac's audio outputs, and a way to make one the system output.
enum OutputDevices {
    struct Device: Equatable {
        var id: AudioDeviceID
        var name: String
        var isDefault: Bool
    }

    static func all() -> [Device] {
        let current = defaultOutput()
        return ids().compactMap { id -> Device? in
            guard channels(id) > 0, let name = name(id) else { return nil }
            return Device(id: id, name: name, isDefault: id == current)
        }
    }

    @discardableResult
    static func setDefault(_ id: AudioDeviceID) -> Bool {
        setDefaultStatus(id) == noErr
    }

    nonisolated static func setDefaultStatus(_ id: AudioDeviceID) -> Int32 {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = id
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &device)
    }

    nonisolated static func factsSnapshot() -> (facts: [OutputDeviceFacts], defaultObjectID: UInt32?) {
        let current = DefaultOutput.current()
        let facts: [OutputDeviceFacts] = ids().map { id in
            OutputDeviceFacts(
                objectID: UInt32(id),
                uid: string(id, kAudioDevicePropertyDeviceUID) ?? "",
                name: name(id) ?? "",
                transportCode: uint32(id, kAudioDevicePropertyTransportType),
                outputChannels: channels(id),
                canBeDefault: boolProperty(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeOutput),
                isHidden: boolProperty(id, kAudioDevicePropertyIsHidden, scope: kAudioObjectPropertyScopeGlobal),
                isAlive: boolProperty(id, kAudioDevicePropertyDeviceIsAlive, scope: kAudioObjectPropertyScopeGlobal)
            )
        }
        return (facts, current.map { UInt32($0) })
    }

    nonisolated static func currentDefaultIdentity() -> (uid: String?, name: String?) {
        guard let current = DefaultOutput.current() else { return (nil, nil) }
        let uid = string(current, kAudioDevicePropertyDeviceUID)
        let cleaned = name(current).flatMap { OutputName.clean($0) }
        return (uid, cleaned)
    }

    private nonisolated static func defaultOutput() -> AudioDeviceID {
        DefaultOutput.current() ?? AudioDeviceID(0)
    }

    private nonisolated static func ids() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &list) == noErr else { return [] }
        // The aggregates Zeus builds for shaping and listening are never an output to choose.
        return list.filter { id in
            !ZeusAudioDevices.isOwnAggregate(uid: string(id, kAudioDevicePropertyDeviceUID) ?? "", name: name(id) ?? "")
        }
    }

    private nonisolated static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private nonisolated static func uint32(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private nonisolated static func boolProperty(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> Bool? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    private nonisolated static func channels(_ id: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private nonisolated static func name(_ id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

/// Menu target for the output list.
@MainActor
final class OutputDeviceTarget: NSObject {
    static let shared = OutputDeviceTarget()

    @objc func choose(_ item: NSMenuItem) {
        guard let id = item.representedObject as? AudioDeviceID else { return }
        OutputDevices.setDefault(id)
    }
}
