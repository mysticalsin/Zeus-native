import CZeusVisual
import Foundation
import os
import ZeusCore

/// Safe Swift RAII wrappers over the zero-dependency Rust `zeus-utils` C-ABI
/// linked through `CZeusVisual` (`libzeus_visual.a`).
enum ZeusRustScroll {
    static func transform(
        rawY: Double,
        rawX: Double,
        isContinuous: Bool,
        modifiers: UInt32,
        config: MouseUtilityTransform.Config,
        reduceMotion: Bool,
        excludedApp: Bool
    ) -> (deltaY: Double, deltaX: Double, changed: Bool) {
        let cCfg = ZeusScrollConfig(
            reverse_vertical: config.reverseWheel ? 1 : 0,
            reverse_horizontal: config.reverseHorizontal ? 1 : 0,
            linear_scroll: config.linearScroll ? 1 : 0,
            linear_lines: config.linearLines,
            sideways_modifier_mask: config.sidewaysModifierMask,
            smooth_scroll: config.smoothScroll ? 1 : 0,
            smooth_speed: config.smoothSpeed,
            smooth_response: config.smoothResponse,
            reduce_motion: reduceMotion ? 1 : 0,
            excluded_app: excludedApp ? 1 : 0
        )
        let out = zeus_utils_transform_scroll(rawY, rawX, isContinuous ? 1 : 0, modifiers, cCfg)
        return (out.delta_y, out.delta_x, out.changed != 0)
    }

    static func zoomStep(
        rawY: Double,
        isContinuous: Bool,
        modifiers: UInt32,
        zoomModifierMask: UInt32,
        excludedApp: Bool
    ) -> Int32 {
        zeus_utils_scroll_zoom_step(
            rawY,
            isContinuous ? 1 : 0,
            modifiers,
            zoomModifierMask,
            excludedApp ? 1 : 0
        )
    }
}

final class RustSmoothScroll2D: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_smooth_new()
    }

    deinit {
        zeus_utils_smooth_free(handle)
    }

    func configure(speed: Double, response: Double) {
        lock.withLockUnchecked {
            zeus_utils_smooth_configure(handle, speed, response)
        }
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_smooth_reset(handle)
        }
    }

    func addImpulse(ticksY: Double, ticksX: Double, reduceMotion: Bool) -> (immediate: (Double, Double)?, needsTimer: Bool) {
        lock.withLockUnchecked { () -> (immediate: (Double, Double)?, needsTimer: Bool) in
            let res = zeus_utils_smooth_add(handle, ticksY, ticksX, reduceMotion ? 1 : 0)
            if res.still_active == 2 {
                return ((res.delta_y, res.delta_x), false)
            }
            return (nil, res.still_active != 0)
        }
    }

    func step(dt: Double) -> (deltaY: Double, deltaX: Double, stillActive: Bool) {
        lock.withLockUnchecked { () -> (deltaY: Double, deltaX: Double, stillActive: Bool) in
            let res = zeus_utils_smooth_step(handle, dt)
            return (res.delta_y, res.delta_x, res.still_active != 0)
        }
    }
}

final class RustMouseDebounce: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_mouse_debounce_new()
    }

    deinit {
        zeus_utils_mouse_debounce_free(handle)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_mouse_debounce_reset(handle)
        }
    }

    func shouldDropDown(button: UInt8, now: TimeInterval, windowMs: Double) -> Bool {
        lock.withLockUnchecked { () -> Bool in
            zeus_utils_mouse_debounce_down(handle, button, now, windowMs) != 0
        }
    }

    func shouldDropUp(button: UInt8) -> Bool {
        lock.withLockUnchecked { () -> Bool in
            zeus_utils_mouse_debounce_up(handle, button) != 0
        }
    }
}

final class RustKeyDebounce: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_key_debounce_new()
    }

    deinit {
        zeus_utils_key_debounce_free(handle)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_key_debounce_reset(handle)
        }
    }

    func shouldDrop(keyCode: UInt16, isAutorepeat: Bool, now: TimeInterval, windowMs: Double) -> Bool {
        lock.withLockUnchecked { () -> Bool in
            zeus_utils_key_debounce_check(handle, keyCode, isAutorepeat ? 1 : 0, now, windowMs) != 0
        }
    }
}

final class RustSuperKey: @unchecked Sendable {
    enum Decision: Int32 {
        case passThrough = 0
        case consumeTrigger = 1
        case rewriteChord = 2
        case emitTapAction = 3
    }

    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_super_key_new()
    }

    deinit {
        zeus_utils_super_key_free(handle)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_super_key_reset(handle)
        }
    }

    func onTriggerDown(now: TimeInterval, excludedApp: Bool) -> Decision {
        lock.withLockUnchecked { () -> Decision in
            Decision(rawValue: zeus_utils_super_key_trigger_down(handle, now, excludedApp ? 1 : 0)) ?? .passThrough
        }
    }

    func onOtherKeyDown(excludedApp: Bool) -> Decision {
        lock.withLockUnchecked { () -> Decision in
            Decision(rawValue: zeus_utils_super_key_other_down(handle, excludedApp ? 1 : 0)) ?? .passThrough
        }
    }

    func onTriggerUp(now: TimeInterval, excludedApp: Bool) -> Decision {
        lock.withLockUnchecked { () -> Decision in
            Decision(rawValue: zeus_utils_super_key_trigger_up(handle, now, excludedApp ? 1 : 0)) ?? .passThrough
        }
    }
}

final class RustQuitProtection: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_quit_protect_new()
    }

    deinit {
        zeus_utils_quit_protect_free(handle)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_quit_protect_reset(handle)
        }
    }

    func onKeyDown(
        keyCode: UInt16,
        isAutorepeat: Bool,
        modifiers: UInt32,
        now: TimeInterval,
        mode: WindowUtilitiesPolicy.QuitProtectionMode,
        holdMs: Double = 650,
        doubleWindowMs: Double = 500,
        requiredExtraMod: UInt32 = UtilityShortcutRegistry.modOption
    ) -> (action: Int32, progress: Double) {
        lock.withLockUnchecked { () -> (action: Int32, progress: Double) in
            let v = zeus_utils_quit_protect_down(
                handle, keyCode, isAutorepeat ? 1 : 0, modifiers, now,
                mode.rawValue, holdMs, doubleWindowMs, requiredExtraMod
            )
            return (v.action, v.progress)
        }
    }

    func onKeyUp(keyCode: UInt16) {
        lock.withLockUnchecked {
            zeus_utils_quit_protect_up(handle, keyCode)
        }
    }

    func cancelHold() {
        lock.withLockUnchecked {
            zeus_utils_quit_protect_cancel_hold(handle)
        }
    }

    func tickHold(now: TimeInterval, holdMs: Double = 650) -> (action: Int32, progress: Double) {
        lock.withLockUnchecked { () -> (action: Int32, progress: Double) in
            let v = zeus_utils_quit_protect_tick(handle, now, holdMs)
            return (v.action, v.progress)
        }
    }
}

final class RustButtonGesture: @unchecked Sendable {
    enum Direction: Int32 {
        case none = 0
        case click = 1
        case left = 2
        case right = 3
        case up = 4
        case down = 5
    }

    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_button_gesture_new()
    }

    deinit {
        zeus_utils_button_gesture_free(handle)
    }

    func onDown(button: UInt8, x: Double, y: Double) {
        lock.withLockUnchecked {
            zeus_utils_button_gesture_down(handle, button, x, y)
        }
    }

    func onDrag(button: UInt8, x: Double, y: Double, thresholdPt: Double = 48) -> Direction {
        lock.withLockUnchecked { () -> Direction in
            Direction(rawValue: zeus_utils_button_gesture_drag(handle, button, x, y, thresholdPt)) ?? .none
        }
    }

    func onUp(button: UInt8) -> Direction {
        lock.withLockUnchecked { () -> Direction in
            Direction(rawValue: zeus_utils_button_gesture_up(handle, button)) ?? .none
        }
    }
}

final class RustFocusFollowsMouse: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_focus_mouse_new()
    }

    deinit {
        zeus_utils_focus_mouse_free(handle)
    }

    func reset() {
        lock.withLockUnchecked {
            zeus_utils_focus_mouse_reset(handle)
        }
    }

    func update(hoveredWindow: UInt64, now: TimeInterval, delayMs: Double, suppressed: Bool) -> UInt64 {
        lock.withLockUnchecked { () -> UInt64 in
            zeus_utils_focus_mouse_update(handle, hoveredWindow, now, delayMs, suppressed ? 1 : 0)
        }
    }
}

final class RustSnippetRing: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let handle: OpaquePointer

    init() {
        handle = zeus_utils_snippet_ring_new()
    }

    deinit {
        zeus_utils_snippet_ring_free(handle)
    }

    func clear() {
        lock.withLockUnchecked {
            zeus_utils_snippet_ring_clear(handle)
        }
    }

    func push(scalar: UInt32) {
        lock.withLockUnchecked {
            zeus_utils_snippet_ring_push(handle, scalar)
        }
    }

    /// Zero-allocation trigger match against a pre-encoded NUL-separated UTF-8 buffer.
    func matchLongest(encodedUTF8: [UInt8]) -> (index: Int, charCount: Int)? {
        guard !encodedUTF8.isEmpty else { return nil }
        return lock.withLockUnchecked { () -> (index: Int, charCount: Int)? in
            var chars: Int32 = 0
            let idx = encodedUTF8.withUnsafeBufferPointer { buf -> Int32 in
                zeus_utils_snippet_ring_match(handle, buf.baseAddress, buf.count, &chars)
            }
            guard idx >= 0, chars > 0 else { return nil }
            return (Int(idx), Int(chars))
        }
    }

    func matchLongest(triggers: [String]) -> (index: Int, charCount: Int)? {
        guard !triggers.isEmpty else { return nil }
        // Preserve 1:1 indices while preventing embedded NUL bytes from splitting a trigger.
        let safe = triggers.map { $0.contains("\0") ? "" : $0 }
        return matchLongest(encodedUTF8: Array(safe.joined(separator: "\0").utf8))
    }
}

enum ZeusRustWindows {
    static func snapFrame(zone: WindowSnapZone, visible: TileRect, gap: Double = 0) -> TileRect {
        let r = zeus_utils_snap_frame(
            zone.rawValue,
            ZeusRect(x: visible.x, y: visible.y, width: visible.width, height: visible.height),
            gap
        )
        return TileRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    static func edgeSnapZone(px: Double, py: Double, visible: TileRect, edgeMargin: Double = 16, cornerSize: Double = 90) -> WindowSnapZone? {
        let code = zeus_utils_edge_snap_zone(
            px, py,
            ZeusRect(x: visible.x, y: visible.y, width: visible.width, height: visible.height),
            edgeMargin,
            cornerSize
        )
        return WindowSnapZone(rawValue: code)
    }

    static func moveFrameBetweenDisplays(window: TileRect, fromDisplay: TileRect, toDisplay: TileRect) -> TileRect {
        let r = zeus_utils_move_frame_display(
            ZeusRect(x: window.x, y: window.y, width: window.width, height: window.height),
            ZeusRect(x: fromDisplay.x, y: fromDisplay.y, width: fromDisplay.width, height: fromDisplay.height),
            ZeusRect(x: toDisplay.x, y: toDisplay.y, width: toDisplay.width, height: toDisplay.height)
        )
        return TileRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    static func dockCycleNext(count: Int, current: Int) -> Int {
        guard count > 1 else { return 0 }
        let normalized = current >= 0 ? (current % count) : 0
        return Int(zeus_utils_dock_cycle_next(Int32(clamping: count), Int32(clamping: normalized)))
    }
}
