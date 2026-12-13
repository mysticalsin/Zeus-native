//! Panic-free C-ABI exports for `zeus-utils` consumed by Swift through `CZeusVisual`.

use crate::fans::{CurvePoint, FanControlMode, FanControllerMachine};
use crate::input::{
    scroll_zoom_step, transform_scroll, ButtonGestureMachine, FocusFollowsMouseMachine,
    KeyDebounce, MultiButtonDebounce, QuitProtectMode, QuitProtectionMachine, ScrollConfig,
    SmoothScroll2D, SnippetRingBuffer, SuperKeyMachine,
};
use crate::telemetry::{AlertEngine, AlertSample, AlertThresholds, TelemetryChannel, TelemetryRing};
use crate::windows::{
    dock_cycle_next_index, edge_snap_zone, move_frame_between_displays, snap_frame, Rect, SnapZone,
};

#[repr(C)]
pub struct ZeusScrollConfig {
    pub reverse_vertical: i32,
    pub reverse_horizontal: i32,
    pub linear_scroll: i32,
    pub linear_lines: f64,
    pub sideways_modifier_mask: u32,
    pub smooth_scroll: i32,
    pub smooth_speed: f64,
    pub smooth_response: f64,
    pub reduce_motion: i32,
    pub excluded_app: i32,
}

#[repr(C)]
pub struct ZeusScrollOutput {
    pub delta_y: f64,
    pub delta_x: f64,
    pub changed: i32,
}

#[repr(C)]
pub struct ZeusScrollStep {
    pub delta_y: f64,
    pub delta_x: f64,
    pub still_active: i32,
}

#[repr(C)]
pub struct ZeusQuitVerdict {
    pub action: i32,
    pub progress: f64,
}

#[repr(C)]
pub struct ZeusRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl From<ZeusRect> for Rect {
    fn from(r: ZeusRect) -> Self {
        Rect { x: r.x, y: r.y, width: r.width, height: r.height }
    }
}

impl From<Rect> for ZeusRect {
    fn from(r: Rect) -> Self {
        ZeusRect { x: r.x, y: r.y, width: r.width, height: r.height }
    }
}

#[no_mangle]
pub extern "C" fn zeus_utils_transform_scroll(
    raw_y: f64,
    raw_x: f64,
    is_continuous: i32,
    modifiers: u32,
    cfg: ZeusScrollConfig,
) -> ZeusScrollOutput {
    let out = transform_scroll(
        raw_y,
        raw_x,
        is_continuous != 0,
        modifiers,
        ScrollConfig {
            reverse_vertical: cfg.reverse_vertical != 0,
            reverse_horizontal: cfg.reverse_horizontal != 0,
            linear_scroll: cfg.linear_scroll != 0,
            linear_lines: cfg.linear_lines,
            sideways_modifier_mask: cfg.sideways_modifier_mask,
            smooth_scroll: cfg.smooth_scroll != 0,
            smooth_speed: cfg.smooth_speed,
            smooth_response: cfg.smooth_response,
            reduce_motion: cfg.reduce_motion != 0,
            excluded_app: cfg.excluded_app != 0,
        },
    );
    ZeusScrollOutput {
        delta_y: out.delta_y,
        delta_x: out.delta_x,
        changed: i32::from(out.changed),
    }
}

#[no_mangle]
pub extern "C" fn zeus_utils_scroll_zoom_step(
    raw_y: f64,
    is_continuous: i32,
    modifiers: u32,
    zoom_modifier_mask: u32,
    excluded_app: i32,
) -> i32 {
    scroll_zoom_step(
        raw_y,
        is_continuous != 0,
        modifiers,
        zoom_modifier_mask,
        excluded_app != 0,
    )
}

// MARK: SmoothScroll2D

pub struct ZeusSmoothScrollBox(SmoothScroll2D);

#[no_mangle]
pub extern "C" fn zeus_utils_smooth_new() -> *mut ZeusSmoothScrollBox {
    Box::into_raw(Box::new(ZeusSmoothScrollBox(SmoothScroll2D::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_smooth_free(ptr: *mut ZeusSmoothScrollBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_smooth_configure(ptr: *mut ZeusSmoothScrollBox, speed: f64, response: f64) {
    if let Some(b) = ptr.as_mut() {
        b.0.configure(speed, response);
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_smooth_reset(ptr: *mut ZeusSmoothScrollBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

/// Adds a 2D impulse. Returns `still_active == 2` when Reduce Motion emitted immediate pixels in `(delta_y, delta_x)`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_smooth_add(
    ptr: *mut ZeusSmoothScrollBox,
    ticks_y: f64,
    ticks_x: f64,
    reduce_motion: i32,
) -> ZeusScrollStep {
    let Some(b) = ptr.as_mut() else {
        return ZeusScrollStep { delta_y: 0.0, delta_x: 0.0, still_active: 0 };
    };
    if let Some((py, px)) = b.0.add_impulse(ticks_y, ticks_x, reduce_motion != 0) {
        return ZeusScrollStep { delta_y: py, delta_x: px, still_active: 2 };
    }
    ZeusScrollStep {
        delta_y: 0.0,
        delta_x: 0.0,
        still_active: i32::from(b.0.is_active()),
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_smooth_step(ptr: *mut ZeusSmoothScrollBox, dt: f64) -> ZeusScrollStep {
    let Some(b) = ptr.as_mut() else {
        return ZeusScrollStep { delta_y: 0.0, delta_x: 0.0, still_active: 0 };
    };
    let (dy, dx) = b.0.step(dt);
    ZeusScrollStep {
        delta_y: dy,
        delta_x: dx,
        still_active: i32::from(b.0.is_active()),
    }
}

// MARK: MultiButtonDebounce

pub struct ZeusMouseDebounceBox(MultiButtonDebounce);

#[no_mangle]
pub extern "C" fn zeus_utils_mouse_debounce_new() -> *mut ZeusMouseDebounceBox {
    Box::into_raw(Box::new(ZeusMouseDebounceBox(MultiButtonDebounce::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_mouse_debounce_free(ptr: *mut ZeusMouseDebounceBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_mouse_debounce_reset(ptr: *mut ZeusMouseDebounceBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_mouse_debounce_down(
    ptr: *mut ZeusMouseDebounceBox,
    button: u8,
    now_s: f64,
    window_ms: f64,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    i32::from(b.0.on_down(button, now_s, window_ms))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_mouse_debounce_up(ptr: *mut ZeusMouseDebounceBox, button: u8) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    i32::from(b.0.on_up(button))
}

// MARK: KeyDebounce

pub struct ZeusKeyDebounceBox(KeyDebounce);

#[no_mangle]
pub extern "C" fn zeus_utils_key_debounce_new() -> *mut ZeusKeyDebounceBox {
    Box::into_raw(Box::new(ZeusKeyDebounceBox(KeyDebounce::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_key_debounce_free(ptr: *mut ZeusKeyDebounceBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_key_debounce_reset(ptr: *mut ZeusKeyDebounceBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_key_debounce_check(
    ptr: *mut ZeusKeyDebounceBox,
    keycode: u16,
    is_autorepeat: i32,
    now_s: f64,
    window_ms: f64,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    i32::from(b.0.should_drop(keycode, is_autorepeat != 0, now_s, window_ms))
}

// MARK: SuperKeyMachine

pub struct ZeusSuperKeyBox(SuperKeyMachine);

#[no_mangle]
pub extern "C" fn zeus_utils_super_key_new() -> *mut ZeusSuperKeyBox {
    Box::into_raw(Box::new(ZeusSuperKeyBox(SuperKeyMachine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_super_key_free(ptr: *mut ZeusSuperKeyBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_super_key_reset(ptr: *mut ZeusSuperKeyBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_super_key_trigger_down(
    ptr: *mut ZeusSuperKeyBox,
    now_s: f64,
    excluded_app: i32,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.on_trigger_down(now_s, excluded_app != 0) as i32
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_super_key_other_down(
    ptr: *mut ZeusSuperKeyBox,
    excluded_app: i32,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.on_other_key_down(excluded_app != 0) as i32
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_super_key_trigger_up(
    ptr: *mut ZeusSuperKeyBox,
    now_s: f64,
    excluded_app: i32,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.on_trigger_up(now_s, excluded_app != 0) as i32
}

// MARK: QuitProtectionMachine

pub struct ZeusQuitProtectBox(QuitProtectionMachine);

#[no_mangle]
pub extern "C" fn zeus_utils_quit_protect_new() -> *mut ZeusQuitProtectBox {
    Box::into_raw(Box::new(ZeusQuitProtectBox(QuitProtectionMachine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_free(ptr: *mut ZeusQuitProtectBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_reset(ptr: *mut ZeusQuitProtectBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_down(
    ptr: *mut ZeusQuitProtectBox,
    keycode: u16,
    is_autorepeat: i32,
    modifiers: u32,
    now_s: f64,
    mode: i32,
    hold_ms: f64,
    double_window_ms: f64,
    required_extra_mod: u32,
) -> ZeusQuitVerdict {
    let Some(b) = ptr.as_mut() else {
        return ZeusQuitVerdict { action: 0, progress: 0.0 };
    };
    let parsed_mode = match mode {
        1 => QuitProtectMode::DoublePress,
        2 => QuitProtectMode::ExtraModifier,
        _ => QuitProtectMode::Hold,
    };
    let v = b.0.on_key_down(
        keycode,
        is_autorepeat != 0,
        modifiers,
        now_s,
        parsed_mode,
        hold_ms,
        double_window_ms,
        required_extra_mod,
    );
    ZeusQuitVerdict { action: v.action, progress: v.progress }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_up(ptr: *mut ZeusQuitProtectBox, keycode: u16) {
    if let Some(b) = ptr.as_mut() {
        b.0.on_key_up(keycode);
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_cancel_hold(ptr: *mut ZeusQuitProtectBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.cancel_hold();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_quit_protect_tick(
    ptr: *mut ZeusQuitProtectBox,
    now_s: f64,
    hold_ms: f64,
) -> ZeusQuitVerdict {
    let Some(b) = ptr.as_mut() else {
        return ZeusQuitVerdict { action: 0, progress: 0.0 };
    };
    let v = b.0.tick_hold(now_s, hold_ms);
    ZeusQuitVerdict { action: v.action, progress: v.progress }
}

// MARK: ButtonGestureMachine

pub struct ZeusButtonGestureBox(ButtonGestureMachine);

#[no_mangle]
pub extern "C" fn zeus_utils_button_gesture_new() -> *mut ZeusButtonGestureBox {
    Box::into_raw(Box::new(ZeusButtonGestureBox(ButtonGestureMachine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_button_gesture_free(ptr: *mut ZeusButtonGestureBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_button_gesture_down(
    ptr: *mut ZeusButtonGestureBox,
    button: u8,
    x: f64,
    y: f64,
) {
    if let Some(b) = ptr.as_mut() {
        b.0.on_down(button, x, y);
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_button_gesture_drag(
    ptr: *mut ZeusButtonGestureBox,
    button: u8,
    x: f64,
    y: f64,
    threshold_pt: f64,
) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.on_drag(button, x, y, threshold_pt) as i32
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_button_gesture_up(ptr: *mut ZeusButtonGestureBox, button: u8) -> i32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.on_up(button) as i32
}

// MARK: FocusFollowsMouseMachine

pub struct ZeusFocusMouseBox(FocusFollowsMouseMachine);

#[no_mangle]
pub extern "C" fn zeus_utils_focus_mouse_new() -> *mut ZeusFocusMouseBox {
    Box::into_raw(Box::new(ZeusFocusMouseBox(FocusFollowsMouseMachine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_focus_mouse_free(ptr: *mut ZeusFocusMouseBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_focus_mouse_reset(ptr: *mut ZeusFocusMouseBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_focus_mouse_update(
    ptr: *mut ZeusFocusMouseBox,
    hovered_window: u64,
    now_s: f64,
    delay_ms: f64,
    suppressed: i32,
) -> u64 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.update(hovered_window, now_s, delay_ms, suppressed != 0)
}

// MARK: SnippetRingBuffer

pub struct ZeusSnippetRingBox(SnippetRingBuffer);

#[no_mangle]
pub extern "C" fn zeus_utils_snippet_ring_new() -> *mut ZeusSnippetRingBox {
    Box::into_raw(Box::new(ZeusSnippetRingBox(SnippetRingBuffer::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_snippet_ring_free(ptr: *mut ZeusSnippetRingBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_snippet_ring_clear(ptr: *mut ZeusSnippetRingBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.clear();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_snippet_ring_push(ptr: *mut ZeusSnippetRingBox, scalar: u32) {
    if let (Some(b), Some(ch)) = (ptr.as_mut(), char::from_u32(scalar)) {
        b.0.push(ch);
    }
}

/// Matches against a NUL-separated UTF-8 buffer of triggers (`triggers_ptr`, `triggers_len`) without allocating.
/// Returns the matched trigger index (>= 0) and writes its character count to `out_chars`, or -1.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_snippet_ring_match(
    ptr: *const ZeusSnippetRingBox,
    triggers_ptr: *const u8,
    triggers_len: usize,
    out_chars: *mut i32,
) -> i32 {
    if let Some(out) = out_chars.as_mut() {
        *out = 0;
    }
    if triggers_len == 0 || triggers_len > isize::MAX as usize {
        return -1;
    }
    let (Some(b), false) = (ptr.as_ref(), triggers_ptr.is_null()) else {
        return -1;
    };
    let bytes = core::slice::from_raw_parts(triggers_ptr, triggers_len);
    let Ok(joined) = core::str::from_utf8(bytes) else {
        return -1;
    };
    if let Some((idx, char_len)) = b.0.match_longest_iter(joined.split('\0')) {
        if idx > i32::MAX as usize {
            return -1;
        }
        if let Some(out) = out_chars.as_mut() {
            *out = char_len.min(i32::MAX as usize) as i32;
        }
        return idx as i32;
    }
    -1
}

// MARK: Window Geometry

#[no_mangle]
pub extern "C" fn zeus_utils_snap_frame(zone: i32, visible: ZeusRect, gap: f64) -> ZeusRect {
    snap_frame(SnapZone::from_i32(zone), visible.into(), gap).into()
}

#[no_mangle]
pub extern "C" fn zeus_utils_edge_snap_zone(
    px: f64,
    py: f64,
    visible: ZeusRect,
    edge_margin: f64,
    corner_size: f64,
) -> i32 {
    edge_snap_zone(px, py, visible.into(), edge_margin, corner_size) as i32
}

#[no_mangle]
pub extern "C" fn zeus_utils_move_frame_display(
    window: ZeusRect,
    from_display: ZeusRect,
    to_display: ZeusRect,
) -> ZeusRect {
    move_frame_between_displays(window.into(), from_display.into(), to_display.into()).into()
}

#[no_mangle]
pub extern "C" fn zeus_utils_dock_cycle_next(count: i32, current: i32) -> i32 {
    if count <= 0 || current < 0 {
        return 0;
    }
    dock_cycle_next_index(count as usize, current as usize) as i32
}

// MARK: Fan Curve DSP & Thermal Safety

#[repr(C)]
pub struct ZeusFanCurvePoint {
    pub temp_c: f64,
    pub fraction: f64,
}

#[repr(C)]
pub struct ZeusFanEvalResult {
    pub target_rpm: f64,
    pub fraction: f64,
    pub release_to_auto: i32,
    pub safety_tripped: i32,
}

pub struct ZeusFanControllerBox(FanControllerMachine);

#[no_mangle]
pub extern "C" fn zeus_utils_fan_new() -> *mut ZeusFanControllerBox {
    Box::into_raw(Box::new(ZeusFanControllerBox(FanControllerMachine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_fan_free(ptr: *mut ZeusFanControllerBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_fan_reset(ptr: *mut ZeusFanControllerBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_fan_configure(
    ptr: *mut ZeusFanControllerBox,
    mode: i32,
    manual_rpm: f64,
    hysteresis_c: f64,
    safety_cutoff_c: f64,
    stale_timeout_s: f64,
) {
    if let Some(b) = ptr.as_mut() {
        b.0.configure(
            FanControlMode::from_i32(mode),
            manual_rpm,
            hysteresis_c,
            safety_cutoff_c,
            stale_timeout_s,
        );
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_fan_set_curve(
    ptr: *mut ZeusFanControllerBox,
    points: *const ZeusFanCurvePoint,
    count: usize,
) {
    let Some(b) = ptr.as_mut() else { return };
    if points.is_null() || count == 0 {
        b.0.set_curve(&[]);
        return;
    }
    let clamped = count.min(64);
    let raw = core::slice::from_raw_parts(points, clamped);
    let mut buf = Vec::with_capacity(clamped);
    for item in raw {
        buf.push(CurvePoint {
            temp_c: item.temp_c,
            fraction: item.fraction,
        });
    }
    b.0.set_curve(&buf);
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_fan_eval(
    ptr: *mut ZeusFanControllerBox,
    temp_c: f64,
    sensor_age_s: f64,
    min_rpm: f64,
    max_rpm: f64,
) -> ZeusFanEvalResult {
    let Some(b) = ptr.as_mut() else {
        return ZeusFanEvalResult {
            target_rpm: 0.0,
            fraction: 0.0,
            release_to_auto: 1,
            safety_tripped: 0,
        };
    };
    let r = b.0.eval(temp_c, sensor_age_s, min_rpm, max_rpm);
    ZeusFanEvalResult {
        target_rpm: r.target_rpm,
        fraction: r.fraction,
        release_to_auto: i32::from(r.release_to_auto),
        safety_tripped: i32::from(r.safety_tripped),
    }
}

// MARK: Telemetry Ring Buffers & Session Totals

pub struct ZeusTelemetryRingBox(TelemetryRing);

#[no_mangle]
pub extern "C" fn zeus_utils_telemetry_ring_new() -> *mut ZeusTelemetryRingBox {
    Box::into_raw(Box::new(ZeusTelemetryRingBox(TelemetryRing::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_free(ptr: *mut ZeusTelemetryRingBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_clear(ptr: *mut ZeusTelemetryRingBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.clear_all();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_reset_session(ptr: *mut ZeusTelemetryRingBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset_session();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_push(
    ptr: *mut ZeusTelemetryRingBox,
    cpu_pct: f64,
    gpu_pct: f64,
    mem_pct: f64,
    temp_c: f64,
    fan_rpm: f64,
    net_down_bps: f64,
    net_up_bps: f64,
    delta_down_bytes: u64,
    delta_up_bytes: u64,
) {
    if let Some(b) = ptr.as_mut() {
        b.0.push_sample(
            cpu_pct,
            gpu_pct,
            mem_pct,
            temp_c,
            fan_rpm,
            net_down_bps,
            net_up_bps,
            delta_down_bytes,
            delta_up_bytes,
        );
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_copy(
    ptr: *const ZeusTelemetryRingBox,
    channel: i32,
    out_ptr: *mut f64,
    max_len: usize,
) -> usize {
    let (Some(b), Some(ch)) = (ptr.as_ref(), TelemetryChannel::from_i32(channel)) else {
        return 0;
    };
    if out_ptr.is_null() || max_len == 0 || max_len > (isize::MAX as usize) / core::mem::size_of::<f64>() {
        return 0;
    }
    let slice = core::slice::from_raw_parts_mut(out_ptr, max_len);
    b.0.copy_history(ch, slice)
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_session_down(ptr: *const ZeusTelemetryRingBox) -> u64 {
    ptr.as_ref().map(|b| b.0.session_down_bytes()).unwrap_or(0)
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_telemetry_ring_session_up(ptr: *const ZeusTelemetryRingBox) -> u64 {
    ptr.as_ref().map(|b| b.0.session_up_bytes()).unwrap_or(0)
}

// MARK: Sustained Multi-Condition Alert Engine

#[repr(C)]
pub struct ZeusAlertThresholds {
    pub cpu_percent: f64,
    pub gpu_percent: f64,
    pub fan_rpm: f64,
    pub temp_c: f64,
    pub memory_percent: f64,
    pub disk_low_bytes: u64,
    pub cooldown_s: f64,
    pub sustained_samples: u32,
}

#[repr(C)]
pub struct ZeusAlertSample {
    pub cpu_percent: f64,
    pub gpu_percent: f64,
    pub fan_rpm: f64,
    pub temp_c: f64,
    pub memory_percent: f64,
    pub memory_pressure_level: i32,
    pub disk_free_bytes: u64,
    pub disk_total_bytes: u64,
    pub network_online: i32,
}

pub struct ZeusAlertEngineBox(AlertEngine);

#[no_mangle]
pub extern "C" fn zeus_utils_alert_engine_new() -> *mut ZeusAlertEngineBox {
    Box::into_raw(Box::new(ZeusAlertEngineBox(AlertEngine::default())))
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_alert_engine_free(ptr: *mut ZeusAlertEngineBox) {
    if !ptr.is_null() {
        drop(Box::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_alert_engine_reset(ptr: *mut ZeusAlertEngineBox) {
    if let Some(b) = ptr.as_mut() {
        b.0.reset();
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_alert_engine_set_thresholds(
    ptr: *mut ZeusAlertEngineBox,
    t: ZeusAlertThresholds,
) {
    if let Some(b) = ptr.as_mut() {
        b.0.set_thresholds(AlertThresholds {
            cpu_percent: t.cpu_percent,
            gpu_percent: t.gpu_percent,
            fan_rpm: t.fan_rpm,
            temp_c: t.temp_c,
            memory_percent: t.memory_percent,
            disk_low_bytes: t.disk_low_bytes,
            cooldown_s: t.cooldown_s,
            sustained_samples: t.sustained_samples,
        });
    }
}

#[no_mangle]
pub unsafe extern "C" fn zeus_utils_alert_engine_eval(
    ptr: *mut ZeusAlertEngineBox,
    sample: ZeusAlertSample,
    enabled: i32,
    now_s: f64,
) -> u32 {
    let Some(b) = ptr.as_mut() else { return 0 };
    b.0.evaluate(
        AlertSample {
            cpu_percent: sample.cpu_percent,
            gpu_percent: sample.gpu_percent,
            fan_rpm: sample.fan_rpm,
            temp_c: sample.temp_c,
            memory_percent: sample.memory_percent,
            memory_pressure_level: sample.memory_pressure_level,
            disk_free_bytes: sample.disk_free_bytes,
            disk_total_bytes: sample.disk_total_bytes,
            network_online: sample.network_online != 0,
        },
        enabled != 0,
        now_s,
    )
}

// MARK: Wave 3 — Calculator, Unit Converter, Emoji Search, URL Cleaner, Agent Log Parser

unsafe fn read_utf8_slice<'a>(ptr: *const u8, len: usize) -> Option<&'a str> {
    if ptr.is_null() || len == 0 {
        return Some("");
    }
    if len > isize::MAX as usize {
        return None;
    }
    let bytes = std::slice::from_raw_parts(ptr, len);
    std::str::from_utf8(bytes).ok()
}

/// Copies a UTF-8 string into a caller-provided buffer on a valid char boundary.
unsafe fn write_utf8_buf(s: &str, out_ptr: *mut u8, out_cap: usize) -> usize {
    if out_ptr.is_null() || out_cap == 0 {
        return 0;
    }
    let bytes = s.as_bytes();
    let mut n = bytes.len().min(out_cap);
    while n > 0 && !s.is_char_boundary(n) {
        n -= 1;
    }
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), out_ptr, n);
    n
}

/// Evaluates math expression or unit conversion.
/// Writes `formatted\tdetail` to `out_ptr`, returns 1 on match or 0 on non-math text.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_calc_eval(
    input_ptr: *const u8,
    input_len: usize,
    out_ptr: *mut u8,
    out_cap: usize,
    out_written: *mut usize,
    out_value: *mut f64,
) -> i32 {
    if !out_written.is_null() {
        *out_written = 0;
    }
    if !out_value.is_null() {
        *out_value = 0.0;
    }
    let Some(query) = read_utf8_slice(input_ptr, input_len) else { return 0 };
    let Some(res) = crate::calc::evaluate_query(query) else { return 0 };
    if !out_value.is_null() {
        *out_value = res.value;
    }
    let payload = format!("{}\t{}", res.formatted, res.detail);
    let written = write_utf8_buf(&payload, out_ptr, out_cap);
    if !out_written.is_null() {
        *out_written = written;
    }
    1
}

/// Evaluates unit conversions only (`12 km to mi`, `72 f to c`).
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_unit_convert(
    input_ptr: *const u8,
    input_len: usize,
    out_ptr: *mut u8,
    out_cap: usize,
    out_written: *mut usize,
    out_value: *mut f64,
) -> i32 {
    if !out_written.is_null() {
        *out_written = 0;
    }
    if !out_value.is_null() {
        *out_value = 0.0;
    }
    let Some(query) = read_utf8_slice(input_ptr, input_len) else { return 0 };
    let Some(res) = crate::calc::convert_unit(query) else { return 0 };
    if !out_value.is_null() {
        *out_value = res.value;
    }
    let payload = format!("{}\t{}", res.formatted, res.detail);
    let written = write_utf8_buf(&payload, out_ptr, out_cap);
    if !out_written.is_null() {
        *out_written = written;
    }
    1
}

/// Searches built-in emoji table. Writes newline-separated `glyph\tname\tcategory` rows.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_emoji_search(
    query_ptr: *const u8,
    query_len: usize,
    limit: usize,
    out_ptr: *mut u8,
    out_cap: usize,
) -> usize {
    let Some(query) = read_utf8_slice(query_ptr, query_len) else { return 0 };
    let tsv = crate::emoji::search_emoji_tsv(query, limit);
    write_utf8_buf(&tsv, out_ptr, out_cap)
}

/// Cleans tracking query parameters and unwraps safe click-tracking redirects.
/// Returns `0=NotUrl, 1=Kept, 2=Cleaned, 3=Plain`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_clean_url(
    input_ptr: *const u8,
    input_len: usize,
    out_ptr: *mut u8,
    out_cap: usize,
    out_written: *mut usize,
    out_stripped: *mut usize,
) -> i32 {
    if !out_written.is_null() {
        *out_written = 0;
    }
    if !out_stripped.is_null() {
        *out_stripped = 0;
    }
    let Some(raw) = read_utf8_slice(input_ptr, input_len) else { return 0 };
    let res = crate::url::clean_url(raw);
    let written = write_utf8_buf(&res.cleaned, out_ptr, out_cap);
    if !out_written.is_null() {
        *out_written = written;
    }
    if !out_stripped.is_null() {
        *out_stripped = res.stripped_count;
    }
    res.status as i32
}

/// Parses OpenCode (0), Copilot (1), or Cursor (2) local log lines into compact TSV rows:
/// `timestamp\tmodel\tproject\tinput\toutput\tcache_write\tcache_read`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_parse_agent_logs(
    provider_kind: i32,
    input_ptr: *const u8,
    input_len: usize,
    out_ptr: *mut u8,
    out_cap: usize,
) -> usize {
    let provider = match provider_kind {
        0 => crate::agents::AgentProviderKind::OpenCode,
        1 => crate::agents::AgentProviderKind::Copilot,
        2 => crate::agents::AgentProviderKind::Cursor,
        _ => return 0,
    };
    let Some(text) = read_utf8_slice(input_ptr, input_len) else { return 0 };
    let tsv = crate::agents::parse_agent_logs_tsv(provider, text);
    write_utf8_buf(&tsv, out_ptr, out_cap)
}

// MARK: Symlink-Safe Filesystem Scanner (App Management Suite)

#[repr(C)]
pub struct ZeusOwnedBytes {
    pub ptr: *mut u8,
    pub len: usize,
    pub cap: usize,
}

impl ZeusOwnedBytes {
    fn empty() -> Self {
        Self {
            ptr: std::ptr::null_mut(),
            len: 0,
            cap: 0,
        }
    }

    fn from_string(s: String) -> Self {
        let mut bytes = s.into_bytes();
        if bytes.is_empty() || bytes.capacity() == 0 {
            return Self::empty();
        }
        let ptr = bytes.as_mut_ptr();
        let len = bytes.len();
        let cap = bytes.capacity();
        std::mem::forget(bytes);
        Self { ptr, len, cap }
    }
}

/// Frees a `ZeusOwnedBytes` buffer previously returned by a `zeus_utils_scan_*` function.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_bytes_free(buf: ZeusOwnedBytes) {
    if !buf.ptr.is_null() && buf.cap > 0 && buf.len <= buf.cap {
        drop(Vec::from_raw_parts(buf.ptr, buf.len, buf.cap));
    }
}

/// Computes logical byte size of `path` confined strictly inside `allowed_root` without following symlinks.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_dir_size_bytes(
    path_ptr: *const u8,
    path_len: usize,
    allowed_root_ptr: *const u8,
    allowed_root_len: usize,
) -> u64 {
    let Some(path) = read_utf8_slice(path_ptr, path_len) else { return 0 };
    let Some(root) = read_utf8_slice(allowed_root_ptr, allowed_root_len) else { return 0 };
    crate::scanner::dir_size_bytes(std::path::Path::new(path), root)
}

/// Scans `~/Library/Caches`, `~/Library/Logs`, and orphaned `~/Library/Containers`.
/// `installed_ids` is a NUL-separated UTF-8 list of installed app bundle IDs.
/// Returns a UTF-8 JSON array that the caller must release via `zeus_utils_bytes_free`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_scan_cleaner(
    home_ptr: *const u8,
    home_len: usize,
    installed_ids_ptr: *const u8,
    installed_ids_len: usize,
    min_age_days: u64,
    now_epoch_s: u64,
) -> ZeusOwnedBytes {
    let Some(home) = read_utf8_slice(home_ptr, home_len) else {
        return ZeusOwnedBytes::empty();
    };
    let mut installed = std::collections::HashSet::new();
    if let Some(raw_ids) = read_utf8_slice(installed_ids_ptr, installed_ids_len) {
        for id in raw_ids.split('\0') {
            let trimmed = id.trim();
            if !trimmed.is_empty() {
                installed.insert(trimmed.to_ascii_lowercase());
            }
        }
    }
    let effective_now = if now_epoch_s > 0 {
        now_epoch_s
    } else {
        crate::scanner::current_epoch_s()
    };
    let items = crate::scanner::scan_cleaner(home, &installed, min_age_days, effective_now);
    ZeusOwnedBytes::from_string(crate::scanner::entries_to_json(&items, "category"))
}

/// Scans all 11 user `~/Library` leftover buckets for `(bundle_id, app_name)`.
/// Returns a UTF-8 JSON array that the caller must release via `zeus_utils_bytes_free`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_scan_app_leftovers(
    home_ptr: *const u8,
    home_len: usize,
    bundle_id_ptr: *const u8,
    bundle_id_len: usize,
    app_name_ptr: *const u8,
    app_name_len: usize,
    now_epoch_s: u64,
) -> ZeusOwnedBytes {
    let Some(home) = read_utf8_slice(home_ptr, home_len) else {
        return ZeusOwnedBytes::empty();
    };
    let Some(bundle_id) = read_utf8_slice(bundle_id_ptr, bundle_id_len) else {
        return ZeusOwnedBytes::empty();
    };
    let app_name = read_utf8_slice(app_name_ptr, app_name_len).unwrap_or("");
    let effective_now = if now_epoch_s > 0 {
        now_epoch_s
    } else {
        crate::scanner::current_epoch_s()
    };
    let items = crate::scanner::scan_app_leftovers(home, bundle_id, app_name, effective_now);
    ZeusOwnedBytes::from_string(crate::scanner::entries_to_json(&items, "bucket"))
}

/// Scans messaging attachment & cache directories inside `home` matching `min_age_days` and `min_bytes`.
/// Returns a UTF-8 JSON array that the caller must release via `zeus_utils_bytes_free`.
#[no_mangle]
pub unsafe extern "C" fn zeus_utils_scan_messaging_downloads(
    home_ptr: *const u8,
    home_len: usize,
    min_age_days: u64,
    min_bytes: u64,
    now_epoch_s: u64,
) -> ZeusOwnedBytes {
    let Some(home) = read_utf8_slice(home_ptr, home_len) else {
        return ZeusOwnedBytes::empty();
    };
    let effective_now = if now_epoch_s > 0 {
        now_epoch_s
    } else {
        crate::scanner::current_epoch_s()
    };
    let items = crate::scanner::scan_messaging_downloads(home, min_age_days, min_bytes, effective_now);
    ZeusOwnedBytes::from_string(crate::scanner::entries_to_json(&items, "app"))
}


