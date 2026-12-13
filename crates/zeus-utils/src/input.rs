//! Allocation-free real-time input DSP and explicit state machines for Zeus.
//!
//! Covers smooth/linear/sideways scrolling, multi-button mouse debounce,
//! keyboard chatter debounce, Super key tap-vs-chord, Quit/Close protection,
//! extra-button drag gestures, live snippet ring-buffer matching, and
//! focus-follows-mouse dwell detection.

/// Bitmask for modifier keys matching Swift/CGEvent flags passed over FFI.
pub const MOD_SHIFT: u32 = 1 << 0;
pub const MOD_CONTROL: u32 = 1 << 1;
pub const MOD_OPTION: u32 = 1 << 2;
pub const MOD_COMMAND: u32 = 1 << 3;

#[inline]
fn sanitize_finite(v: f64, fallback: f64) -> f64 {
    if v.is_finite() { v } else { fallback }
}

/// Configuration for external mouse scroll transformations.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScrollConfig {
    pub reverse_vertical: bool,
    pub reverse_horizontal: bool,
    pub linear_scroll: bool,
    pub linear_lines: f64,
    pub sideways_modifier_mask: u32,
    pub smooth_scroll: bool,
    pub smooth_speed: f64,
    pub smooth_response: f64,
    pub reduce_motion: bool,
    pub excluded_app: bool,
}

impl Default for ScrollConfig {
    fn default() -> Self {
        Self {
            reverse_vertical: false,
            reverse_horizontal: false,
            linear_scroll: false,
            linear_lines: 3.0,
            sideways_modifier_mask: 0,
            smooth_scroll: false,
            smooth_speed: 1.0,
            smooth_response: 22.0,
            reduce_motion: false,
            excluded_app: false,
        }
    }
}

/// Result of transforming a discrete mouse scroll event.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ScrollOutput {
    pub delta_y: f64,
    pub delta_x: f64,
    pub handled_by_smooth: bool,
    pub changed: bool,
}

/// Pure scroll-wheel transform for external notched mice (`is_continuous == false`).
/// Trackpad continuous gestures and excluded apps are always returned untouched.
pub fn transform_scroll(
    raw_y: f64,
    raw_x: f64,
    is_continuous: bool,
    modifiers: u32,
    cfg: ScrollConfig,
) -> ScrollOutput {
    let ry = sanitize_finite(raw_y, 0.0).clamp(-1e6, 1e6);
    let rx = sanitize_finite(raw_x, 0.0).clamp(-1e6, 1e6);
    if is_continuous || cfg.excluded_app {
        return ScrollOutput {
            delta_y: ry,
            delta_x: rx,
            handled_by_smooth: false,
            changed: false,
        };
    }

    let mut y = ry;
    let mut x = rx;
    let mut changed = false;

    if cfg.linear_scroll {
        let lines = sanitize_finite(cfg.linear_lines, 3.0).clamp(1.0, 12.0);
        if y.abs() > 0.0 {
            y = y.signum() * lines;
            changed = true;
        }
        if x.abs() > 0.0 {
            x = x.signum() * lines;
            changed = true;
        }
    }

    if cfg.reverse_vertical && y.abs() > 0.0 {
        y = -y;
        changed = true;
    }
    if cfg.reverse_horizontal && x.abs() > 0.0 {
        x = -x;
        changed = true;
    }

    // Hold chosen modifier to turn vertical wheel movement into horizontal scroll.
    if cfg.sideways_modifier_mask != 0
        && (modifiers & cfg.sideways_modifier_mask) == cfg.sideways_modifier_mask
        && y.abs() > 0.0
    {
        let sum = x + y;
        x = if sum.is_finite() { sum } else { y.signum() * 1_000_000.0 };
        y = 0.0;
        changed = true;
    }

    // Apply scroll speed multiplier when smooth scrolling is off or Reduce Motion bypasses smooth easing.
    if !cfg.smooth_scroll || cfg.reduce_motion {
        let speed = sanitize_finite(cfg.smooth_speed, 1.0).clamp(0.25, 4.0);
        if (speed - 1.0).abs() > 1e-6 {
            if y.abs() > 0.0 {
                let prod = y * speed;
                y = if prod.is_finite() { prod } else { y.signum() * 1_000_000.0 };
                changed = true;
            }
            if x.abs() > 0.0 {
                let prod = x * speed;
                x = if prod.is_finite() { prod } else { x.signum() * 1_000_000.0 };
                changed = true;
            }
        }
    }

    y = sanitize_finite(y, 0.0).clamp(-1_000_000.0, 1_000_000.0);
    x = sanitize_finite(x, 0.0).clamp(-1_000_000.0, 1_000_000.0);

    ScrollOutput {
        delta_y: y,
        delta_x: x,
        handled_by_smooth: false,
        changed,
    }
}

/// Modifier + discrete mouse wheel zoom decision.
/// Returns `+1` for zoom in, `-1` for zoom out, or `0` to pass through untouched.
pub fn scroll_zoom_step(
    raw_y: f64,
    is_continuous: bool,
    modifiers: u32,
    zoom_modifier_mask: u32,
    excluded_app: bool,
) -> i32 {
    let ry = sanitize_finite(raw_y, 0.0);
    if is_continuous
        || excluded_app
        || zoom_modifier_mask == 0
        || (modifiers & zoom_modifier_mask) != zoom_modifier_mask
        || ry.abs() < 1e-6
    {
        return 0;
    }
    if ry > 0.0 { 1 } else { -1 }
}

/// 2D exponential-decay smooth scroll integrator with adjustable speed & response.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SmoothScroll2D {
    pub rem_y: f64,
    pub rem_x: f64,
    pub speed: f64,
    pub response: f64,
}

impl Default for SmoothScroll2D {
    fn default() -> Self {
        Self {
            rem_y: 0.0,
            rem_x: 0.0,
            speed: 1.0,
            response: 22.0,
        }
    }
}

impl SmoothScroll2D {
    pub const BASE_PIXELS_PER_NOTCH: f64 = 36.0;
    pub const MAX_REMAINING: f64 = 2400.0;
    pub const STOP_EPSILON: f64 = 0.25;

    pub fn configure(&mut self, speed: f64, response: f64) {
        self.speed = sanitize_finite(speed, 1.0).clamp(0.25, 4.0);
        self.response = sanitize_finite(response, 22.0).clamp(8.0, 48.0);
    }

    pub fn is_active(&self) -> bool {
        self.rem_y.abs() > 0.0 || self.rem_x.abs() > 0.0
    }

    pub fn reset(&mut self) {
        self.rem_y = 0.0;
        self.rem_x = 0.0;
    }

    /// Adds a 2D notched wheel impulse (in ticks/lines). Returns `Some((px_y, px_x))`
    /// when Reduce Motion is enabled so the caller emits an immediate non-animated scroll.
    pub fn add_impulse(&mut self, ticks_y: f64, ticks_x: f64, reduce_motion: bool) -> Option<(f64, f64)> {
        let ty = sanitize_finite(ticks_y, 0.0).clamp(-1_000.0, 1_000.0);
        let tx = sanitize_finite(ticks_x, 0.0).clamp(-1_000.0, 1_000.0);
        let py = (ty * Self::BASE_PIXELS_PER_NOTCH * self.speed).clamp(-Self::MAX_REMAINING, Self::MAX_REMAINING);
        let px = (tx * Self::BASE_PIXELS_PER_NOTCH * self.speed).clamp(-Self::MAX_REMAINING, Self::MAX_REMAINING);
        if py.abs() == 0.0 && px.abs() == 0.0 {
            return None;
        }
        if reduce_motion {
            self.reset();
            return Some((py, px));
        }
        if (self.rem_y > 0.0 && py < 0.0) || (self.rem_y < 0.0 && py > 0.0) {
            self.rem_y = 0.0;
        }
        if (self.rem_x > 0.0 && px < 0.0) || (self.rem_x < 0.0 && px > 0.0) {
            self.rem_x = 0.0;
        }
        self.rem_y = (self.rem_y + py).clamp(-Self::MAX_REMAINING, Self::MAX_REMAINING);
        self.rem_x = (self.rem_x + px).clamp(-Self::MAX_REMAINING, Self::MAX_REMAINING);
        None
    }

    /// Advances the 2D integrator by `dt` seconds and returns `(emit_y, emit_x)`.
    /// Non-positive or non-finite `dt` returns `(0, 0)` without wiping pending scroll distance.
    pub fn step(&mut self, dt: f64) -> (f64, f64) {
        if !dt.is_finite() || dt <= 0.0 || !self.is_active() {
            return (0.0, 0.0);
        }
        let clamped_dt = dt.min(0.05);
        let frac = 1.0 - (-self.response * clamped_dt).exp();

        let dy = Self::step_axis(&mut self.rem_y, frac);
        let dx = Self::step_axis(&mut self.rem_x, frac);
        (dy, dx)
    }

    fn step_axis(rem: &mut f64, frac: f64) -> f64 {
        if rem.abs() < Self::STOP_EPSILON {
            let tail = *rem;
            *rem = 0.0;
            return tail;
        }
        let delta = *rem * frac;
        *rem -= delta;
        if rem.abs() < Self::STOP_EPSILON {
            let tail = *rem;
            *rem = 0.0;
            delta + tail
        } else {
            delta
        }
    }
}

/// Independent per-button mouse click bounce filter (supports buttons 0..7).
/// Normal clicks pass with zero delay; hardware switch bounces inside `window_ms` are dropped
/// along with their matching `mouse_up`.
#[derive(Clone, Debug)]
pub struct MultiButtonDebounce {
    last_down: [Option<f64>; 8],
    suppress_up: [bool; 8],
}

impl Default for MultiButtonDebounce {
    fn default() -> Self {
        Self {
            last_down: [None; 8],
            suppress_up: [false; 8],
        }
    }
}

impl MultiButtonDebounce {
    pub const MAX_WINDOW_MS: f64 = 5000.0;

    pub fn reset(&mut self) {
        self.last_down = [None; 8];
        self.suppress_up = [false; 8];
    }

    /// Evaluates a mouse-down on `button` (0=left, 1=right, 2=middle, 3..7=extra).
    /// Returns `true` if the event is a bounce and MUST be dropped.
    pub fn on_down(&mut self, button: u8, now_s: f64, window_ms: f64) -> bool {
        let idx = button as usize;
        if idx >= self.last_down.len() || !now_s.is_finite() || now_s.abs() >= 1e12 {
            return false;
        }
        let win = sanitize_finite(window_ms, 0.0).clamp(0.0, Self::MAX_WINDOW_MS);
        if win <= 0.0 {
            self.last_down[idx] = Some(now_s);
            self.suppress_up[idx] = false;
            return false;
        }
        if let Some(prev) = self.last_down[idx] {
            let elapsed_ms = (now_s - prev) * 1000.0;
            if elapsed_ms.is_finite() && elapsed_ms >= 0.0 && elapsed_ms < win {
                self.suppress_up[idx] = true;
                return true;
            }
        }
        self.last_down[idx] = Some(now_s);
        self.suppress_up[idx] = false;
        false
    }

    /// Evaluates a mouse-up on `button`. Returns `true` if it matches a dropped bounce down.
    pub fn on_up(&mut self, button: u8) -> bool {
        let idx = button as usize;
        if idx >= self.suppress_up.len() {
            return false;
        }
        if self.suppress_up[idx] {
            self.suppress_up[idx] = false;
            return true;
        }
        false
    }
}

/// Independent per-keycode keyboard chatter filter (keycodes 0..255).
/// OS autorepeat events are never dropped; physical switch chatter arriving faster than
/// `window_ms` after the last physical key-down of the same key is filtered.
#[derive(Clone, Debug)]
pub struct KeyDebounce {
    last_down: [Option<f64>; 256],
}

impl Default for KeyDebounce {
    fn default() -> Self {
        Self {
            last_down: [None; 256],
        }
    }
}

impl KeyDebounce {
    pub const MAX_WINDOW_MS: f64 = 5000.0;

    pub fn reset(&mut self) {
        self.last_down = [None; 256];
    }

    /// Returns `true` if this key-down is hardware chatter and should be dropped.
    pub fn should_drop(&mut self, keycode: u16, is_autorepeat: bool, now_s: f64, window_ms: f64) -> bool {
        if is_autorepeat || keycode >= 256 || !now_s.is_finite() || now_s.abs() >= 1e12 {
            return false;
        }
        let win = sanitize_finite(window_ms, 0.0).clamp(0.0, Self::MAX_WINDOW_MS);
        let idx = keycode as usize;
        if win <= 0.0 {
            self.last_down[idx] = Some(now_s);
            return false;
        }
        if let Some(prev) = self.last_down[idx] {
            let elapsed_ms = (now_s - prev) * 1000.0;
            if elapsed_ms.is_finite() && elapsed_ms >= 0.0 && elapsed_ms < win {
                return true;
            }
        }
        self.last_down[idx] = Some(now_s);
        false
    }
}

/// Explicit state machine for Super / Hyper key (Caps Lock or Right modifier).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SuperKeyPhase {
    Idle,
    HeldPending,
    ChordActive,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum SuperKeyDecision {
    PassThrough = 0,
    ConsumeTrigger = 1,
    RewriteChord = 2,
    EmitTapAction = 3,
}

#[derive(Clone, Copy, Debug)]
pub struct SuperKeyMachine {
    pub phase: SuperKeyPhase,
    pressed_at: f64,
    pub tap_max_ms: f64,
}

impl Default for SuperKeyMachine {
    fn default() -> Self {
        Self {
            phase: SuperKeyPhase::Idle,
            pressed_at: 0.0,
            tap_max_ms: 300.0,
        }
    }
}

impl SuperKeyMachine {
    pub fn reset(&mut self) {
        self.phase = SuperKeyPhase::Idle;
        self.pressed_at = 0.0;
    }

    pub fn on_trigger_down(&mut self, now_s: f64, excluded_app: bool) -> SuperKeyDecision {
        if excluded_app {
            self.reset();
            return SuperKeyDecision::PassThrough;
        }
        if !now_s.is_finite() {
            return SuperKeyDecision::ConsumeTrigger;
        }
        if self.phase == SuperKeyPhase::Idle {
            self.phase = SuperKeyPhase::HeldPending;
            self.pressed_at = now_s;
        }
        SuperKeyDecision::ConsumeTrigger
    }

    pub fn on_other_key_down(&mut self, excluded_app: bool) -> SuperKeyDecision {
        if excluded_app {
            return SuperKeyDecision::PassThrough;
        }
        match self.phase {
            SuperKeyPhase::Idle => SuperKeyDecision::PassThrough,
            SuperKeyPhase::HeldPending | SuperKeyPhase::ChordActive => {
                self.phase = SuperKeyPhase::ChordActive;
                SuperKeyDecision::RewriteChord
            }
        }
    }

    pub fn on_trigger_up(&mut self, now_s: f64, excluded_app: bool) -> SuperKeyDecision {
        let prev = self.phase;
        let pressed = self.pressed_at;
        self.reset();
        if excluded_app {
            return SuperKeyDecision::PassThrough;
        }
        match prev {
            SuperKeyPhase::Idle => SuperKeyDecision::PassThrough,
            SuperKeyPhase::ChordActive => SuperKeyDecision::ConsumeTrigger,
            SuperKeyPhase::HeldPending => {
                if !now_s.is_finite() || !pressed.is_finite() {
                    return SuperKeyDecision::ConsumeTrigger;
                }
                let elapsed_ms = (now_s - pressed) * 1000.0;
                if elapsed_ms.is_finite() && elapsed_ms >= 0.0 && elapsed_ms <= self.tap_max_ms {
                    SuperKeyDecision::EmitTapAction
                } else {
                    SuperKeyDecision::ConsumeTrigger
                }
            }
        }
    }
}

/// Quit (Cmd+Q) / Close (Cmd+W) protection mode.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum QuitProtectMode {
    Hold = 0,
    DoublePress = 1,
    ExtraModifier = 2,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct QuitProtectVerdict {
    /// 0 = allow through, 1 = block & show prompt/progress, 2 = completed (trigger quit/close)
    pub action: i32,
    /// Progress 0.0..1.0 for Hold mode UI pill.
    pub progress: f64,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct QuitProtectionMachine {
    hold_started_at: Option<f64>,
    hold_keycode: u16,
    completed_until_key_up: bool,
    completed_keycode: u16,
    last_tap_at: Option<f64>,
    last_tap_keycode: u16,
}

impl QuitProtectionMachine {
    pub fn reset(&mut self) {
        self.hold_started_at = None;
        self.hold_keycode = 0;
        self.completed_until_key_up = false;
        self.completed_keycode = 0;
        self.last_tap_at = None;
        self.last_tap_keycode = 0;
    }

    /// Cancels an active Hold cycle (for example, when Command is released before Q/W).
    pub fn cancel_hold(&mut self) {
        self.hold_started_at = None;
        self.completed_until_key_up = false;
    }

    /// Evaluates a protected `Cmd+Q` or `Cmd+W` key-down (including repeats).
    pub fn on_key_down(
        &mut self,
        keycode: u16,
        is_autorepeat: bool,
        modifiers: u32,
        now_s: f64,
        mode: QuitProtectMode,
        hold_ms: f64,
        double_window_ms: f64,
        required_extra_mod: u32,
    ) -> QuitProtectVerdict {
        match mode {
            QuitProtectMode::ExtraModifier => {
                self.hold_started_at = None;
                self.completed_until_key_up = false;
                let req = if required_extra_mod == 0 { MOD_OPTION } else { required_extra_mod };
                if (modifiers & req) == req {
                    QuitProtectVerdict { action: 0, progress: 1.0 }
                } else {
                    QuitProtectVerdict { action: 1, progress: 0.0 }
                }
            }
            QuitProtectMode::DoublePress => {
                self.hold_started_at = None;
                self.completed_until_key_up = false;
                if !now_s.is_finite() {
                    return QuitProtectVerdict { action: 1, progress: 0.0 };
                }
                if is_autorepeat {
                    return QuitProtectVerdict { action: 1, progress: 0.5 };
                }
                let win = sanitize_finite(double_window_ms, 500.0).clamp(150.0, 2000.0);
                if let Some(prev) = self.last_tap_at {
                    let elapsed = (now_s - prev) * 1000.0;
                    if self.last_tap_keycode == keycode && elapsed.is_finite() && elapsed >= 0.0 && elapsed <= win {
                        self.last_tap_at = None;
                        return QuitProtectVerdict { action: 2, progress: 1.0 };
                    }
                }
                self.last_tap_at = Some(now_s);
                self.last_tap_keycode = keycode;
                QuitProtectVerdict { action: 1, progress: 0.5 }
            }
            QuitProtectMode::Hold => {
                if !now_s.is_finite() {
                    return QuitProtectVerdict { action: 1, progress: 0.0 };
                }
                if self.completed_until_key_up && self.completed_keycode == keycode && is_autorepeat {
                    // Swallow trailing autorepeats after completion until physical keyUp.
                    return QuitProtectVerdict { action: 3, progress: 1.0 };
                }
                let target = sanitize_finite(hold_ms, 650.0).clamp(200.0, 3000.0);
                if !is_autorepeat || self.hold_started_at.is_none() || self.hold_keycode != keycode {
                    self.completed_until_key_up = false;
                    self.hold_started_at = Some(now_s);
                    self.hold_keycode = keycode;
                    return QuitProtectVerdict { action: 1, progress: 0.0 };
                }
                let start = self.hold_started_at.unwrap_or(now_s);
                let elapsed = ((now_s - start) * 1000.0).max(0.0);
                let progress = if elapsed.is_finite() { (elapsed / target).clamp(0.0, 1.0) } else { 0.0 };
                if elapsed.is_finite() && elapsed >= target {
                    self.hold_started_at = None;
                    self.completed_until_key_up = true;
                    self.completed_keycode = keycode;
                    QuitProtectVerdict { action: 2, progress: 1.0 }
                } else {
                    QuitProtectVerdict { action: 1, progress }
                }
            }
        }
    }

    pub fn on_key_up(&mut self, keycode: u16) {
        if self.hold_keycode == keycode {
            self.hold_started_at = None;
        }
        if self.completed_keycode == keycode {
            self.completed_until_key_up = false;
        }
    }

    /// Polling tick for Hold mode so the progress bar fills smoothly even before macOS key-repeat starts.
    pub fn tick_hold(&mut self, now_s: f64, hold_ms: f64) -> QuitProtectVerdict {
        let Some(start) = self.hold_started_at else {
            return QuitProtectVerdict { action: 0, progress: 0.0 };
        };
        if !now_s.is_finite() {
            return QuitProtectVerdict { action: 1, progress: 0.0 };
        }
        let target = sanitize_finite(hold_ms, 650.0).clamp(200.0, 3000.0);
        let elapsed = ((now_s - start) * 1000.0).max(0.0);
        let progress = if elapsed.is_finite() { (elapsed / target).clamp(0.0, 1.0) } else { 0.0 };
        if elapsed.is_finite() && elapsed >= target {
            let code = self.hold_keycode;
            self.hold_started_at = None;
            self.completed_until_key_up = true;
            self.completed_keycode = code;
            QuitProtectVerdict { action: 2, progress: 1.0 }
        } else {
            QuitProtectVerdict { action: 1, progress }
        }
    }
}

/// Mouse extra-button drag gesture direction.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum DragGestureDirection {
    None = 0,
    Click = 1,
    Left = 2,
    Right = 3,
    Up = 4,
    Down = 5,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct ButtonGestureMachine {
    active_button: Option<u8>,
    start_x: f64,
    start_y: f64,
    fired: bool,
}

impl ButtonGestureMachine {
    pub fn reset(&mut self) {
        self.active_button = None;
        self.fired = false;
    }

    pub fn on_down(&mut self, button: u8, x: f64, y: f64) {
        if !x.is_finite() || !y.is_finite() {
            self.reset();
            return;
        }
        self.active_button = Some(button);
        self.start_x = x;
        self.start_y = y;
        self.fired = false;
    }

    /// Evaluates pointer movement while extra button is held. Fires once when displacement
    /// crosses `threshold_pt`.
    pub fn on_drag(&mut self, button: u8, x: f64, y: f64, threshold_pt: f64) -> DragGestureDirection {
        if self.active_button != Some(button) || self.fired || !x.is_finite() || !y.is_finite() {
            return DragGestureDirection::None;
        }
        let thresh = sanitize_finite(threshold_pt, 48.0).clamp(16.0, 240.0);
        let dx = x - self.start_x;
        let dy = y - self.start_y;
        if !dx.is_finite() || !dy.is_finite() || dx.hypot(dy) < thresh {
            return DragGestureDirection::None;
        }
        self.fired = true;
        if dx.abs() >= dy.abs() {
            if dx < 0.0 { DragGestureDirection::Left } else { DragGestureDirection::Right }
        } else if dy > 0.0 {
            // AppKit screen coordinates: +Y is Up.
            DragGestureDirection::Up
        } else {
            DragGestureDirection::Down
        }
    }

    /// Releases the button. Returns `Click` if no drag gesture fired during the hold.
    pub fn on_up(&mut self, button: u8) -> DragGestureDirection {
        if self.active_button != Some(button) {
            return DragGestureDirection::None;
        }
        let was_fired = self.fired;
        self.reset();
        if was_fired { DragGestureDirection::None } else { DragGestureDirection::Click }
    }
}

/// Dwell state machine for Focus Follows Mouse.
#[derive(Clone, Copy, Debug, Default)]
pub struct FocusFollowsMouseMachine {
    candidate_window: u64,
    entered_at: f64,
    raised_window: u64,
}

impl FocusFollowsMouseMachine {
    pub fn reset(&mut self) {
        self.candidate_window = 0;
        self.entered_at = 0.0;
        self.raised_window = 0;
    }

    /// Updates pointer hover target. Returns `window_id` (> 0) exactly once when the pointer
    /// has dwelled over a new window for at least `delay_ms` and no drag/modifier is active.
    pub fn update(
        &mut self,
        hovered_window: u64,
        now_s: f64,
        delay_ms: f64,
        suppressed: bool,
    ) -> u64 {
        if suppressed || hovered_window == 0 || !now_s.is_finite() {
            self.candidate_window = 0;
            return 0;
        }
        let delay = sanitize_finite(delay_ms, 200.0).clamp(0.0, 2000.0);
        if hovered_window == self.raised_window {
            self.candidate_window = hovered_window;
            return 0;
        }
        if hovered_window != self.candidate_window {
            self.candidate_window = hovered_window;
            self.entered_at = now_s;
            if delay <= 0.0 {
                self.raised_window = hovered_window;
                return hovered_window;
            }
            return 0;
        }
        let elapsed_ms = (now_s - self.entered_at) * 1000.0;
        if elapsed_ms.is_finite() && elapsed_ms >= delay {
            self.raised_window = hovered_window;
            return hovered_window;
        }
        0
    }
}

/// Fixed-capacity UTF-8 character ring buffer for live typed snippet trigger detection.
#[derive(Clone, Debug)]
pub struct SnippetRingBuffer {
    chars: [char; 64],
    len: usize,
}

impl Default for SnippetRingBuffer {
    fn default() -> Self {
        Self {
            chars: ['\0'; 64],
            len: 0,
        }
    }
}

impl SnippetRingBuffer {
    pub fn clear(&mut self) {
        self.len = 0;
    }

    pub fn push(&mut self, ch: char) {
        if ch == '\u{0008}' || ch == '\u{007f}' {
            if self.len > 0 {
                self.len -= 1;
            }
            return;
        }
        if ch == '\n' || ch == '\r' || ch == '\t' || ch == '\u{001b}' {
            self.clear();
            return;
        }
        if self.len < self.chars.len() {
            self.chars[self.len] = ch;
            self.len += 1;
        } else {
            self.chars.copy_within(1.., 0);
            self.chars[self.chars.len() - 1] = ch;
        }
    }

    /// Zero-allocation trigger matcher over any iterator of trigger slices.
    /// Returns `(best_index, char_count)` choosing the longest match with word-boundary protection.
    pub fn match_longest_iter<'a, I>(&self, triggers: I) -> Option<(usize, usize)>
    where
        I: IntoIterator<Item = &'a str>,
    {
        let mut best: Option<(usize, usize)> = None;
        for (idx, trigger) in triggers.into_iter().enumerate() {
            let tlen = trigger.chars().count();
            if tlen == 0 || tlen > self.len {
                continue;
            }
            let start = self.len - tlen;
            let first_ch = trigger.chars().next().unwrap_or('\0');
            if start > 0 && first_ch.is_alphanumeric() {
                let prev = self.chars[start - 1];
                if prev.is_alphanumeric() {
                    continue;
                }
            }
            let matched = self.chars[start..self.len]
                .iter()
                .copied()
                .eq(trigger.chars());
            if matched {
                match best {
                    None => best = Some((idx, tlen)),
                    Some((_, best_len)) if tlen > best_len => best = Some((idx, tlen)),
                    _ => {}
                }
            }
        }
        best
    }

    pub fn match_longest(&self, triggers: &[&str]) -> Option<(usize, usize)> {
        self.match_longest_iter(triggers.iter().copied())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trackpad_and_excluded_apps_pass_through_untouched() {
        let cfg = ScrollConfig {
            reverse_vertical: true,
            reverse_horizontal: true,
            linear_scroll: true,
            linear_lines: 4.0,
            sideways_modifier_mask: MOD_SHIFT,
            ..Default::default()
        };
        let trackpad = transform_scroll(2.5, -1.25, true, MOD_SHIFT, cfg);
        assert_eq!(trackpad.delta_y, 2.5);
        assert_eq!(trackpad.delta_x, -1.25);
        assert!(!trackpad.changed);

        let excluded = transform_scroll(2.5, -1.25, false, MOD_SHIFT, ScrollConfig { excluded_app: true, ..cfg });
        assert_eq!(excluded.delta_y, 2.5);
        assert_eq!(excluded.delta_x, -1.25);
        assert!(!excluded.changed);
    }

    #[test]
    fn linear_scroll_and_independent_direction_and_sideways_modifier() {
        let cfg = ScrollConfig {
            reverse_vertical: true,
            reverse_horizontal: false,
            linear_scroll: true,
            linear_lines: 5.0,
            sideways_modifier_mask: MOD_SHIFT,
            ..Default::default()
        };
        // Fast spin delta=17 collapses to constant -5 lines when linear + vertical invert.
        let normal = transform_scroll(17.0, 0.0, false, 0, cfg);
        assert_eq!(normal.delta_y, -5.0);
        assert_eq!(normal.delta_x, 0.0);

        // Holding Shift moves vertical wheel into horizontal axis.
        let sideways = transform_scroll(17.0, 0.0, false, MOD_SHIFT, cfg);
        assert_eq!(sideways.delta_y, 0.0);
        assert_eq!(sideways.delta_x, -5.0);

        // Independent horizontal inversion leaves vertical untouched.
        let h_only = ScrollConfig { reverse_horizontal: true, ..Default::default() };
        let out = transform_scroll(3.0, 2.0, false, 0, h_only);
        assert_eq!(out.delta_y, 3.0);
        assert_eq!(out.delta_x, -2.0);
    }

    #[test]
    fn smooth_scroll_conserves_total_distance_and_resets_on_reversal() {
        let mut s = SmoothScroll2D::default();
        s.configure(2.0, 20.0);
        assert_eq!(s.add_impulse(1.0, -0.5, false), None);
        let expected_y = SmoothScroll2D::BASE_PIXELS_PER_NOTCH * 2.0;
        let expected_x = -0.5 * SmoothScroll2D::BASE_PIXELS_PER_NOTCH * 2.0;
        let mut sum_y = 0.0;
        let mut sum_x = 0.0;
        for _ in 0..240 {
            let (dy, dx) = s.step(1.0 / 120.0);
            sum_y += dy;
            sum_x += dx;
        }
        assert!(!s.is_active());
        assert!((sum_y - expected_y).abs() < 1e-6);
        assert!((sum_x - expected_x).abs() < 1e-6);

        // Reversal cancels residual momentum immediately.
        s.add_impulse(2.0, 0.0, false);
        assert!(s.rem_y > 0.0);
        s.add_impulse(-1.0, 0.0, false);
        assert!(s.rem_y < 0.0);

        // Reduce motion returns immediate pixels and leaves animator idle.
        let imm = s.add_impulse(1.0, 1.0, true);
        assert_eq!(imm, Some((expected_y, expected_y)));
        assert!(!s.is_active());
    }

    #[test]
    fn multi_button_and_key_debounce_filter_only_chatter() {
        let mut mouse = MultiButtonDebounce::default();
        // Left click passes with zero delay.
        assert!(!mouse.on_down(0, 10.000, 45.0));
        // Bounce on left at +20 ms is dropped + matching up suppressed.
        assert!(mouse.on_down(0, 10.020, 45.0));
        assert!(mouse.on_up(0));
        assert!(!mouse.on_up(0));
        // Independent right click at +25 ms is NOT affected by left click.
        assert!(!mouse.on_down(1, 10.025, 45.0));
        assert!(mouse.on_down(1, 10.040, 45.0));

        let mut kb = KeyDebounce::default();
        assert!(!kb.should_drop(0, false, 1.000, 50.0));
        assert!(kb.should_drop(0, false, 1.020, 50.0));
        // OS autorepeat is never dropped.
        assert!(!kb.should_drop(0, true, 1.025, 50.0));
        // Different key passes immediately.
        assert!(!kb.should_drop(1, false, 1.025, 50.0));
        // Same key after window passes.
        assert!(!kb.should_drop(0, false, 1.060, 50.0));
    }

    #[test]
    fn super_key_distinguishes_tap_chord_and_exclusions() {
        let mut sk = SuperKeyMachine::default();
        // Quick tap emits tap action.
        assert_eq!(sk.on_trigger_down(1.00, false), SuperKeyDecision::ConsumeTrigger);
        assert_eq!(sk.on_trigger_up(1.12, false), SuperKeyDecision::EmitTapAction);
        assert_eq!(sk.phase, SuperKeyPhase::Idle);

        // Chord rewrites other key and suppresses tap on release.
        assert_eq!(sk.on_trigger_down(2.00, false), SuperKeyDecision::ConsumeTrigger);
        assert_eq!(sk.on_other_key_down(false), SuperKeyDecision::RewriteChord);
        assert_eq!(sk.on_trigger_up(2.10, false), SuperKeyDecision::ConsumeTrigger);

        // Excluded app passes straight through.
        assert_eq!(sk.on_trigger_down(3.00, true), SuperKeyDecision::PassThrough);
    }

    #[test]
    fn quit_protection_supports_hold_double_press_and_extra_modifier() {
        let mut qp = QuitProtectionMachine::default();
        // Hold mode: starts at 0.0, reaches 1.0 at 600ms.
        let v0 = qp.on_key_down(12, false, MOD_COMMAND, 10.0, QuitProtectMode::Hold, 600.0, 500.0, 0);
        assert_eq!(v0.action, 1);
        assert_eq!(v0.progress, 0.0);
        let v1 = qp.tick_hold(10.3, 600.0);
        assert_eq!(v1.action, 1);
        assert!((v1.progress - 0.5).abs() < 1e-6);
        let v2 = qp.tick_hold(10.61, 600.0);
        assert_eq!(v2.action, 2);
        // Trailing autorepeats after completion are swallowed (action 3) and do NOT start a second hold.
        let v_rep = qp.on_key_down(12, true, MOD_COMMAND, 10.65, QuitProtectMode::Hold, 600.0, 500.0, 0);
        assert_eq!(v_rep.action, 3);
        qp.on_key_up(12);
        // Releasing Command mid-hold cancels hold cleanly.
        let v_start = qp.on_key_down(12, false, MOD_COMMAND, 12.0, QuitProtectMode::Hold, 600.0, 500.0, 0);
        assert_eq!(v_start.action, 1);
        qp.cancel_hold();
        assert_eq!(qp.tick_hold(13.0, 600.0).action, 0);

        // Double press mode: 1st blocks, 2nd within 500ms completes.
        qp.reset();
        assert_eq!(qp.on_key_down(12, false, MOD_COMMAND, 20.0, QuitProtectMode::DoublePress, 600.0, 500.0, 0).action, 1);
        assert_eq!(qp.on_key_down(12, false, MOD_COMMAND, 20.3, QuitProtectMode::DoublePress, 600.0, 500.0, 0).action, 2);

        // Extra modifier mode: requires Option.
        qp.reset();
        assert_eq!(qp.on_key_down(12, false, MOD_COMMAND, 30.0, QuitProtectMode::ExtraModifier, 600.0, 500.0, MOD_OPTION).action, 1);
        assert_eq!(qp.on_key_down(12, false, MOD_COMMAND | MOD_OPTION, 30.1, QuitProtectMode::ExtraModifier, 600.0, 500.0, MOD_OPTION).action, 0);
    }

    #[test]
    fn snippet_ring_buffer_handles_backspace_boundaries_and_longest_match() {
        let mut buf = SnippetRingBuffer::default();
        let triggers = [";em", ";email", "addr"];
        for ch in "hello ;em".chars() {
            buf.push(ch);
        }
        assert_eq!(buf.match_longest(&triggers), Some((0, 3)));
        for ch in "ail".chars() {
            buf.push(ch);
        }
        assert_eq!(buf.match_longest(&triggers), Some((1, 6)));

        // Backspace unwinds cleanly.
        buf.push('\u{0008}');
        assert_eq!(buf.match_longest(&triggers), None);

        // Word boundary prevents mid-word trigger firing.
        buf.clear();
        for ch in "myaddr".chars() {
            buf.push(ch);
        }
        assert_eq!(buf.match_longest(&triggers), None);
        buf.push(' ');
        for ch in "addr".chars() {
            buf.push(ch);
        }
        assert_eq!(buf.match_longest(&triggers), Some((2, 4)));
    }

    #[test]
    fn button_gesture_and_focus_follows_mouse_state_machines() {
        let mut bg = ButtonGestureMachine::default();
        bg.on_down(3, 100.0, 100.0);
        assert_eq!(bg.on_drag(3, 120.0, 100.0, 48.0), DragGestureDirection::None);
        assert_eq!(bg.on_drag(3, 160.0, 100.0, 48.0), DragGestureDirection::Right);
        // Subsequent drags during same hold don't double-fire; release does not emit Click.
        assert_eq!(bg.on_drag(3, 220.0, 100.0, 48.0), DragGestureDirection::None);
        assert_eq!(bg.on_up(3), DragGestureDirection::None);

        // Short press without drag emits Click.
        bg.on_down(3, 100.0, 100.0);
        assert_eq!(bg.on_up(3), DragGestureDirection::Click);

        let mut ffm = FocusFollowsMouseMachine::default();
        assert_eq!(ffm.update(42, 1.00, 200.0, false), 0);
        assert_eq!(ffm.update(42, 1.15, 200.0, false), 0);
        assert_eq!(ffm.update(42, 1.21, 200.0, false), 42);
        // Already raised window does not re-fire.
        assert_eq!(ffm.update(42, 1.50, 200.0, false), 0);
        // Suppressed during drag resets candidate.
        assert_eq!(ffm.update(99, 1.60, 200.0, true), 0);
        assert_eq!(ffm.update(99, 1.85, 200.0, false), 0);
        assert_eq!(ffm.update(99, 2.06, 200.0, false), 99);
    }

    #[test]
    fn property_walk_input_invariants_never_panic_or_produce_nan() {
        let mut smooth = SmoothScroll2D::default();
        let mut mouse = MultiButtonDebounce::default();
        let mut kb = KeyDebounce::default();
        let mut seed: u64 = 0x5EED_CAFE_1234_5678;
        let next = |s: &mut u64| -> u64 {
            *s = s.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            *s
        };
        let mut t = 0.0;
        for _ in 0..5000 {
            let r = next(&mut seed);
            t += ((r & 0xFF) as f64) * 0.001;
            let ticks_y = (((r >> 8) & 0xF) as f64) - 8.0;
            let ticks_x = (((r >> 12) & 0xF) as f64) - 8.0;
            let cfg = ScrollConfig {
                reverse_vertical: (r & 1) != 0,
                reverse_horizontal: (r & 2) != 0,
                linear_scroll: (r & 4) != 0,
                linear_lines: ((r >> 16) % 10 + 1) as f64,
                sideways_modifier_mask: if (r & 8) != 0 { MOD_SHIFT } else { 0 },
                ..Default::default()
            };
            let out = transform_scroll(ticks_y, ticks_x, false, (r >> 20) as u32 & 0xF, cfg);
            assert!(out.delta_y.is_finite() && out.delta_x.is_finite());
            let _ = smooth.add_impulse(out.delta_y, out.delta_x, false);
            let (sy, sx) = smooth.step(1.0 / 120.0);
            assert!(sy.is_finite() && sx.is_finite());
            let btn = (r >> 24) as u8 & 7;
            if mouse.on_down(btn, t, 40.0) {
                assert!(mouse.on_up(btn));
            }
            let _ = kb.should_drop((r >> 28) as u16 & 0xFF, (r & 16) != 0, t, 35.0);
        }
    }

    #[test]
    fn standalone_scroll_speed_and_scroll_zoom_step() {
        // Standalone speed applies when smooth_scroll is off and does not double-scale when smooth_scroll is on.
        let discrete = transform_scroll(
            2.0,
            -1.0,
            false,
            0,
            ScrollConfig {
                smooth_scroll: false,
                smooth_speed: 2.5,
                ..Default::default()
            },
        );
        assert!(discrete.changed);
        assert!((discrete.delta_y - 5.0).abs() < 1e-6);
        assert!((discrete.delta_x - (-2.5)).abs() < 1e-6);

        let smooth_mode = transform_scroll(
            2.0,
            0.0,
            false,
            0,
            ScrollConfig {
                smooth_scroll: true,
                smooth_speed: 2.5,
                ..Default::default()
            },
        );
        assert!(!smooth_mode.changed);
        assert!((smooth_mode.delta_y - 2.0).abs() < 1e-6);

        // Scroll zoom responds only to discrete wheel with required modifier outside excluded apps.
        assert_eq!(scroll_zoom_step(1.0, false, MOD_OPTION, MOD_OPTION, false), 1);
        assert_eq!(scroll_zoom_step(-2.0, false, MOD_OPTION, MOD_OPTION, false), -1);
        assert_eq!(scroll_zoom_step(1.0, false, 0, MOD_OPTION, false), 0);
        assert_eq!(scroll_zoom_step(1.0, true, MOD_OPTION, MOD_OPTION, false), 0);
        assert_eq!(scroll_zoom_step(1.0, false, MOD_OPTION, MOD_OPTION, true), 0);
        assert_eq!(scroll_zoom_step(f64::NAN, false, MOD_OPTION, MOD_OPTION, false), 0);
    }
}
