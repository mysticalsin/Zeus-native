import AppKit
import CoreAudio
import ZeusCore

/// Consumes media-key events when Accessibility is on so the macOS HUD can stay hidden while Zeus applies the change.
final class SystemHUDEventTap: @unchecked Sendable {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let volumeDevice: () -> AudioObjectID
    private let currentVolume: () -> Float32?
    private let stepBrightness: (Int, Bool) -> Void
    private let shouldSwallowPlaybackKey: (Int) -> Bool
    private let shouldInterceptHUD: () -> Bool
    private let shouldInterceptCursorBrightness: () -> Bool
    private var onChange: () -> Void

    init(
        volumeDevice: @escaping () -> AudioObjectID,
        currentVolume: @escaping () -> Float32?,
        stepBrightness: @escaping (Int, Bool) -> Void = { DisplayBrightness.step(direction: $0, fine: $1) },
        shouldSwallowPlaybackKey: @escaping (Int) -> Bool = { _ in false },
        shouldInterceptHUD: @escaping () -> Bool = { true },
        shouldInterceptCursorBrightness: @escaping () -> Bool = { false },
        onChange: @escaping () -> Void
    ) {
        self.volumeDevice = volumeDevice
        self.currentVolume = currentVolume
        self.stepBrightness = stepBrightness
        self.shouldSwallowPlaybackKey = shouldSwallowPlaybackKey
        self.shouldInterceptHUD = shouldInterceptHUD
        self.shouldInterceptCursorBrightness = shouldInterceptCursorBrightness
        self.onChange = onChange
    }

    func update(enabled: Bool) {
        if enabled, tap != nil { return }
        if !enabled, tap == nil { return }
        stop()
        guard enabled else { return }
        let systemDefined = CGEventType(rawValue: 14)!
        let mask = CGEventMask(1 << systemDefined.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask,
                                          callback: Self.callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let monitor = Unmanaged<SystemHUDEventTap>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = monitor.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14 else { return Unmanaged.passUnretained(event) }
        return monitor.handle(event)
    }

    private func handle(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return Unmanaged.passUnretained(event) }
        let data = ns.data1
        let key = (data & 0xFFFF0000) >> 16
        let state = (data & 0xFF00) >> 8
        let down = state == 0xA
        let up = state == 0xB
        // A press Zeus just posted, including its key-up, is not a launch to block.
        if (down || up), !MediaKeys.isPosting, shouldSwallowPlaybackKey(Int(key)) {
            return nil
        }
        guard down else { return Unmanaged.passUnretained(event) }
        let interceptHUD = shouldInterceptHUD()
        let interceptBrightness = interceptHUD || shouldInterceptCursorBrightness()
        let flags = ns.modifierFlags
        let fine = flags.contains(.shift) && flags.contains(.option)
        switch SystemHUDKeys.action(for: Int(key), fine: fine) {
        case .volumeUp(let fine):
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            if let vol = currentVolume() { SystemVolumeControl.step(device: volumeDevice(), direction: 1, fine: fine, current: vol) }
            onChange()
            return nil
        case .volumeDown(let fine):
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            if let vol = currentVolume() { SystemVolumeControl.step(device: volumeDevice(), direction: -1, fine: fine, current: vol) }
            onChange()
            return nil
        case .toggleMute: // H4: actually toggle it, not just note the change
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            SystemVolumeControl.toggleMute(device: volumeDevice())
            onChange()
            return nil
        case .brightnessUp(let fine): // H5: was backwards (key 2 is up)
            guard interceptBrightness else { return Unmanaged.passUnretained(event) }
            stepBrightness(1, fine)
            onChange()
            return nil
        case .brightnessDown(let fine):
            guard interceptBrightness else { return Unmanaged.passUnretained(event) }
            stepBrightness(-1, fine)
            onChange()
            return nil
        case .illuminationUp(let fine): // H6: real NX_KEYTYPE_ILLUMINATION_UP is 21, not 4
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            KeyboardBacklight.step(direction: 1, fine: fine)
            onChange()
            return nil
        case .illuminationDown(let fine): // H6: real NX_KEYTYPE_ILLUMINATION_DOWN is 22, not 5
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            KeyboardBacklight.step(direction: -1, fine: fine)
            onChange()
            return nil
        case .illuminationToggle:
            guard interceptHUD else { return Unmanaged.passUnretained(event) }
            KeyboardBacklight.toggle()
            onChange()
            return nil
        case .passThrough:
            // H6: keys 4 (Caps Lock) and 5 (Help) land here now, unconsumed, instead of being
            // eaten as "keyboard illumination".
            return Unmanaged.passUnretained(event)
        }
    }
}
