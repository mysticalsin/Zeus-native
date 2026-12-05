import CoreAudio
import Foundation
import ZeusCore

/// One read of the apps, outputs and microphone the sound desk can show.
struct SoundDeskSnapshot: Equatable {
    var apps: [SoundDesk.AppFact]
    var routes: [SoundDesk.RouteFact]
    var mic: SoundDesk.MicFacts
}

/// Writes sound-desk effects on this Mac, then lets the desk read the result back.
///
/// Input mute and input gain use the default input's own properties. The mute word still comes from a
/// later switch read, not from a gain of zero. Per-app level routes through the injected equaliser
/// handler when present (0 to 200% soft-limited); without one it is refused so tests never open a tap.
/// A route is attempted on the process output list and reported refused when the device does not take it.
struct SoundDeskMacPort: SoundDeskPort {
    var applyAppGain: (@MainActor @Sendable (String, Double) -> Bool)?
    var applyAppRoute: (@MainActor @Sendable (String, String?) -> Bool)?

    init(
        applyAppGain: (@MainActor @Sendable (String, Double) -> Bool)? = nil,
        applyAppRoute: (@MainActor @Sendable (String, String?) -> Bool)? = nil
    ) {
        self.applyAppGain = applyAppGain
        self.applyAppRoute = applyAppRoute
    }

    func perform(_ effect: SoundDesk.Effect) -> SoundDeskPortAnswer {
        switch effect {
        case .applyGain(let id, let unit):
            guard let applyAppGain, Thread.isMainThread else {
                return SoundDeskPortAnswer(accepted: false)
            }
            let accepted = MainActor.assumeIsolated { applyAppGain(id, unit) }
            return SoundDeskPortAnswer(accepted: accepted)
        case .routeApp(let id, let uid):
            if let applyAppRoute, Thread.isMainThread {
                let accepted = MainActor.assumeIsolated { applyAppRoute(id, uid) }
                if accepted { return SoundDeskPortAnswer(accepted: true) }
            }
            return SoundDeskPortAnswer(accepted: route(id: id, uid: uid))
        case .writeInputMute(let muted):
            return SoundDeskPortAnswer(accepted: writeMute(muted))
        case .writeInputGain(let unit):
            return SoundDeskPortAnswer(accepted: writeGain(unit))
        }
    }

    func readMicrophone() -> SoundDesk.MicFacts {
        let gain = readGain()
        return SoundDesk.MicFacts(hardware: hardware(), gainAdjustable: gain.adjustable, gain: gain.value)
    }

    @MainActor
    func snapshot(hiding: Set<String>) -> SoundDeskSnapshot {
        let sample = MenuBarSoundSampler.sample(hiding: hiding)
        let apps = sample.apps.map { SoundDesk.AppFact(id: $0.id, name: $0.name, playing: $0.playing) }
        return SoundDeskSnapshot(apps: apps, routes: routes(), mic: readMicrophone())
    }

    private func hardware() -> SoundDesk.MicHardware {
        switch ScribeInputDevice.state() {
        case .muted: .muted
        case .notMuted: .live
        case .noSwitch: .noSwitch
        case .unreadable: .unreadable
        }
    }

    private func writeMute(_ muted: Bool) -> Bool {
        guard let device = defaultInput() else { return false }
        var wrote = false
        for element in AudioObjectPropertyElement(0)...2 {
            var address = ScribeCoreAudio.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeInput, element: element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var value: UInt32 = muted ? 1 : 0
            if AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
                wrote = true
            }
        }
        return wrote
    }

    private func writeGain(_ unit: Double) -> Bool {
        guard unit.isFinite, let device = defaultInput() else { return false }
        let clamped = Float32(min(1, max(0, unit)))
        var wrote = false
        for element in gainElements {
            var address = ScribeCoreAudio.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeInput, element: element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var scalar = clamped
            if AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar) == noErr {
                wrote = true
            }
        }
        return wrote
    }

    private func readGain() -> (adjustable: Bool, value: Double?) {
        guard let device = defaultInput() else { return (false, nil) }
        for element in gainElements {
            var address = ScribeCoreAudio.address(kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeInput, element: element)
            guard AudioObjectHasProperty(device, &address) else { continue }
            var scalar: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &scalar) == noErr, scalar.isFinite else {
                return (true, nil)
            }
            return (true, Double(min(1, max(0, scalar))))
        }
        return (false, nil)
    }

    private func route(id: String, uid: String?) -> Bool {
        guard let object = process(id: id) else { return false }
        let device: AudioObjectID
        if let uid {
            guard let found = Self.device(uid: uid) else { return false }
            device = found
        } else {
            let fallback = AudioProcessMonitor.defaultOutputDeviceID()
            guard fallback != AudioObjectID(kAudioObjectUnknown) else { return false }
            device = fallback
        }
        var address = ScribeCoreAudio.address(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)
        guard AudioObjectHasProperty(object, &address) else { return false }
        var chosen = device
        return AudioObjectSetPropertyData(
            object, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &chosen) == noErr
    }

    private func process(id: String) -> AudioObjectID? {
        let objects = AudioProcessMonitor.readObjectIDs(
            AudioObjectID(kAudioObjectSystemObject),
            ScribeCoreAudio.address(kAudioHardwarePropertyProcessObjectList))
        for object in objects {
            if id.hasPrefix("pid:"), let pid = Int32(id.dropFirst(4)),
               let value = ScribeCoreAudio.readUInt32(object, ScribeCoreAudio.address(kAudioProcessPropertyPID)),
               Int32(exactly: value) == pid {
                return object
            }
            if let bundle = ScribeCoreAudio.readString(object, ScribeCoreAudio.address(kAudioProcessPropertyBundleID)),
               bundle == id {
                return object
            }
        }
        return nil
    }

    private func routes() -> [SoundDesk.RouteFact] {
        OutputDevices.all().compactMap { device in
            guard let uid = ScribeCoreAudio.readString(device.id, ScribeCoreAudio.address(kAudioDevicePropertyDeviceUID)),
                  !uid.isEmpty else { return nil }
            return SoundDesk.RouteFact(uid: uid, name: device.name, isDefault: device.isDefault)
        }
    }

    struct InputDeviceFact: Equatable, Sendable, Identifiable {
        var uid: String
        var name: String
        var isDefault: Bool
        var id: String { uid }
    }

    func inputDevices() -> [InputDeviceFact] {
        let currentDefault = defaultInput()
        var address = ScribeCoreAudio.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else {
            return []
        }
        var out: [InputDeviceFact] = []
        for id in ids {
            var streamAddr = ScribeCoreAudio.address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else { continue }
            guard let uid = ScribeCoreAudio.readString(id, ScribeCoreAudio.address(kAudioDevicePropertyDeviceUID)),
                  !uid.isEmpty else { continue }
            let name = ScribeCoreAudio.readString(id, ScribeCoreAudio.address(kAudioObjectPropertyName)) ?? uid
            out.append(InputDeviceFact(uid: uid, name: name, isDefault: id == currentDefault))
        }
        return out
    }

    @discardableResult
    func setDefaultInput(uid: String) -> Bool {
        guard let deviceID = Self.device(uid: uid) else { return false }
        var chosen = deviceID
        var address = ScribeCoreAudio.address(kAudioHardwarePropertyDefaultInputDevice)
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioObjectID>.size),
            &chosen
        ) == noErr
    }

    @discardableResult
    func setInputGain(_ unit: Double) -> Bool {
        writeGain(unit)
    }

    private func defaultInput() -> AudioObjectID? {
        ScribeCoreAudio.readObjectID(
            AudioObjectID(kAudioObjectSystemObject),
            ScribeCoreAudio.address(kAudioHardwarePropertyDefaultInputDevice))
    }

    private static func device(uid: String) -> AudioObjectID? {
        var address = ScribeCoreAudio.address(kAudioHardwarePropertyTranslateUIDToDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var qualifier = uid as CFString
        let status = withUnsafeMutablePointer(to: &qualifier) { pointer in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), pointer, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private var gainElements: [AudioObjectPropertyElement] {
        [kAudioObjectPropertyElementMain, 1, 2]
    }
}
