import AppKit
import CoreAudio
import Foundation
import ZeusCore

/// One read of sound for the Zeus status item.
///
/// The microphone is the default input's mute switch. The volume is the default output's
/// virtual main volume and its mute switch. An app is included when Core Audio says it is
/// producing output and the Dock can name it. Levels stay empty: a per-app level would mean
/// opening a process tap and reading samples, and this readout does not do that.
@MainActor
enum MenuBarSoundSampler {
    struct AppNames: Sendable {
        let byPID: [Int32: String]
        let byBundle: [String: String]
    }

    static func snapshotApplicationNames() -> AppNames {
        var byPID: [Int32: String] = [:]
        var byBundle: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications {
            let trimmed = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = (trimmed?.isEmpty == false) ? trimmed : nil
            if let visible { byPID[app.processIdentifier] = visible }
            if let bundle = app.bundleIdentifier, !bundle.isEmpty, let visible {
                byBundle[bundle] = visible
            }
        }
        return AppNames(byPID: byPID, byBundle: byBundle)
    }

    static func sample(hiding: Set<String>) -> MenuBarSoundSample {
        sample(hiding: hiding, appNames: snapshotApplicationNames())
    }

    nonisolated static func sample(hiding: Set<String>, appNames: AppNames) -> MenuBarSoundSample {
        let output = outputReading()
        return MenuBarSoundSample(
            microphone: microphone(),
            outputUnit: output.unit,
            outputMuted: output.muted,
            apps: playingApps(hiding: hiding, names: appNames)
        )
    }

    private nonisolated static func microphone() -> MenuBarMicReading {
        switch ScribeInputDevice.state() {
        case .muted: .muted
        case .notMuted: .live
        case .noSwitch: .noSwitch
        case .unreadable: .unreadable
        }
    }

    private nonisolated static func outputReading() -> (unit: Double?, muted: Bool) {
        guard let device = SystemVolume.defaultOutput() else { return (nil, false) }
        let unit = SystemVolume.volume(device).map { Double($0) }
        let address = ScribeCoreAudio.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        let muted = ScribeCoreAudio.readUInt32(device, address).map { $0 != 0 } ?? false
        return (unit, muted)
    }

    /// Apps the person can see that are producing sound. Daemons with no Dock name are left out.
    private nonisolated static func playingApps(hiding: Set<String>, names: AppNames) -> [MenuBarSoundApp] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let objects = objectIDs(system, ScribeCoreAudio.address(kAudioHardwarePropertyProcessObjectList))
        var apps: [MenuBarSoundApp] = []
        for object in objects {
            guard let pidValue = ScribeCoreAudio.readUInt32(object, ScribeCoreAudio.address(kAudioProcessPropertyPID)),
                  let pid = Int32(exactly: pidValue) else { continue }
            guard ScribeCoreAudio.readUInt32(object, ScribeCoreAudio.address(kAudioProcessPropertyIsRunningOutput)) == 1 else { continue }
            let bundle = ScribeCoreAudio.readString(object, ScribeCoreAudio.address(kAudioProcessPropertyBundleID))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bundleID = (bundle?.isEmpty == false) ? bundle : nil
            let id = bundleID ?? "pid:\(pid)"
            if hiding.contains(id) || hiding.contains("pid:\(pid)") { continue }
            guard let name = names.byPID[pid] ?? bundleID.flatMap({ names.byBundle[$0] }) else { continue }
            apps.append(MenuBarSoundApp(id: id, name: name, playing: true, level: nil))
        }
        return apps
    }

    private nonisolated static func objectIDs(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var address = address
        guard AudioObjectHasProperty(object, &address) else { return [] }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }
}
