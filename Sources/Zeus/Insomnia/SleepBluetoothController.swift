import AppKit
import Foundation
import IOKit
import IOKit.hid
import ZeusCore

/// Dynamic wrapper around `IOBluetooth` controller power state so no private header is required.
enum BluetoothPowerBridge {
    private typealias Getter = @convention(c) () -> Int32
    private typealias Setter = @convention(c) (Int32) -> Void

    private nonisolated(unsafe) static let getter: Getter? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY),
              let symbol = dlsym(handle, "IOBluetoothPreferenceGetControllerPowerState") else { return nil }
        return unsafeBitCast(symbol, to: Getter.self)
    }()

    private nonisolated(unsafe) static let setter: Setter? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY),
              let symbol = dlsym(handle, "IOBluetoothPreferenceSetControllerPowerState") else { return nil }
        return unsafeBitCast(symbol, to: Setter.self)
    }()

    nonisolated static var isPoweredOn: Bool? {
        guard let getter else { return nil }
        return getter() != 0
    }

    @discardableResult
    nonisolated static func setPower(_ on: Bool) -> Bool {
        guard let setter else { return false }
        setter(on ? 1 : 0)
        return true
    }

    /// True when at least one external Bluetooth or BLE keyboard, mouse, or trackpad is attached via IOKit HID.
    nonisolated static func hasExternalBluetoothHID() -> Bool {
        let legacyClasses = ["IOBluetoothHIDDriver", "AppleBluetoothHIDKeyboard", "AppleBluetoothHIDMouse"]
        for name in legacyClasses {
            guard let matching = IOServiceMatching(name) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            let next = IOIteratorNext(iterator)
            if next != 0 {
                IOObjectRelease(next)
                return true
            }
        }
        // Modern Apple Silicon and BLE mice/keyboards/trackpads attach via HID services with Transport = Bluetooth / BluetoothLowEnergy.
        let hidClasses = ["AppleDeviceManagementHIDEventService", "IOHIDDevice", "IOHIDEventService"]
        for name in hidClasses {
            guard let matching = IOServiceMatching(name) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            while true {
                let service = IOIteratorNext(iterator)
                if service == 0 { break }
                defer { IOObjectRelease(service) }
                if let transport = IORegistryEntryCreateCFProperty(service, "Transport" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                    let lower = transport.lowercased()
                    if lower.contains("bluetooth") {
                        return true
                    }
                }
            }
        }
        return false
    }
}

/// Opt-in controller that turns Bluetooth off during sleep and restores it on wake.
///
/// Launches off (`bluetooth.offDuringSleep` default false). Zero observers while off.
/// Refuses to power Bluetooth off in clamshell mode when a Bluetooth keyboard or mouse is connected.
@MainActor
final class SleepBluetoothController {
    static let shared = SleepBluetoothController()

    private let defaults = UserDefaults.standard
    private let lid = LidMonitor()
    private var observers: [NSObjectProtocol] = []

    var isEnabled: Bool {
        SettingsStore.shared.bool(SleepBluetoothPolicy.settingID)
    }

    /// At launch: recovers only if a previous run turned Bluetooth off before sleep and quit unexpectedly.
    /// Does nothing else while the switch is off.
    func launch() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        if SleepBluetoothPolicy.shouldRestoreOnWake(
            pendingRestore: defaults.bool(forKey: SleepBluetoothPolicy.pendingRestoreKey)
        ) {
            _ = BluetoothPowerBridge.setPower(true)
            defaults.removeObject(forKey: SleepBluetoothPolicy.pendingRestoreKey)
        }
        sync()
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        if isEnabled {
            start()
        } else {
            stop()
        }
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
        lid.stop()
    }

    private func start() {
        guard observers.isEmpty else { return }
        lid.start()
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleWillSleep() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleDidWake() }
            },
        ]
    }

    private func handleWillSleep() {
        let context = SleepBluetoothPolicy.Context(
            enabled: isEnabled,
            bluetoothOn: BluetoothPowerBridge.isPoweredOn ?? false,
            lidClosed: lid.isClosed,
            hasExternalBluetoothHID: BluetoothPowerBridge.hasExternalBluetoothHID()
        )
        guard SleepBluetoothPolicy.decideOnSleep(context) == .turnOffAndRememberRestore else { return }
        defaults.set(true, forKey: SleepBluetoothPolicy.pendingRestoreKey)
        _ = BluetoothPowerBridge.setPower(false)
    }

    private func handleDidWake() {
        let pending = defaults.bool(forKey: SleepBluetoothPolicy.pendingRestoreKey)
        guard SleepBluetoothPolicy.shouldRestoreOnWake(pendingRestore: pending) else { return }
        _ = BluetoothPowerBridge.setPower(true)
        defaults.removeObject(forKey: SleepBluetoothPolicy.pendingRestoreKey)
    }
}
