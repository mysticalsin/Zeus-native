import Foundation

/// Pure policy for powering Bluetooth off while the Mac sleeps and restoring it on wake.
///
/// Off by default. Refuses to disable Bluetooth in clamshell mode when an external Bluetooth keyboard,
/// mouse, or trackpad is connected so the owner can always wake their Mac.
public enum SleepBluetoothPolicy {
    public static let settingID = "bluetooth.offDuringSleep"
    public static let pendingRestoreKey = "bluetooth.sleepRestorePending"

    public struct Context: Equatable, Sendable {
        public var enabled: Bool
        public var bluetoothOn: Bool
        public var lidClosed: Bool?
        public var hasExternalBluetoothHID: Bool

        public init(enabled: Bool, bluetoothOn: Bool, lidClosed: Bool?, hasExternalBluetoothHID: Bool) {
            self.enabled = enabled
            self.bluetoothOn = bluetoothOn
            self.lidClosed = lidClosed
            self.hasExternalBluetoothHID = hasExternalBluetoothHID
        }
    }

    public enum SleepDecision: Equatable, Sendable {
        case turnOffAndRememberRestore
        case leaveAlone(reason: LeaveAloneReason)
    }

    public enum LeaveAloneReason: Equatable, Sendable {
        case disabled
        case alreadyOff
        case clamshellWithBluetoothInput
    }

    public static func decideOnSleep(_ context: Context) -> SleepDecision {
        guard context.enabled else { return .leaveAlone(reason: .disabled) }
        guard context.bluetoothOn else { return .leaveAlone(reason: .alreadyOff) }
        if context.lidClosed == true, context.hasExternalBluetoothHID {
            return .leaveAlone(reason: .clamshellWithBluetoothInput)
        }
        return .turnOffAndRememberRestore
    }

    /// Wake or crash-recovery always restores Bluetooth when Zeus was the one that turned it off.
    public static func shouldRestoreOnWake(pendingRestore: Bool) -> Bool {
        pendingRestore
    }
}
