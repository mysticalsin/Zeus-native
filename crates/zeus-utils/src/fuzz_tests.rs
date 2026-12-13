//! 10,000-seed deterministic replay-seed adversarial fuzz suite for `zeus-utils`.
//!
//! Replay any failure immediately via:
//! `ZEUS_FUZZ_SEED=<seed> cargo test --manifest-path crates/zeus-utils/Cargo.toml`

use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use std::ptr;

use crate::agents::{parse_agent_logs, parse_agent_logs_tsv, AgentProviderKind};
use crate::calc::{convert_unit, evaluate_math, evaluate_query, format_number};
use crate::emoji::{search_emoji, search_emoji_tsv};
use crate::fans::{CurvePoint, FanControlMode, FanControllerMachine};
use crate::ffi::*;
use crate::input::{
    scroll_zoom_step, transform_scroll, ButtonGestureMachine, FocusFollowsMouseMachine,
    KeyDebounce, MultiButtonDebounce, QuitProtectMode, QuitProtectionMachine, ScrollConfig,
    SmoothScroll2D, SnippetRingBuffer, SuperKeyMachine, MOD_COMMAND, MOD_OPTION, MOD_SHIFT,
};
use crate::scanner::{
    dir_size_bytes, entries_to_json, scan_app_leftovers, scan_cleaner, scan_messaging_downloads,
};
use crate::telemetry::{
    AlertEngine, AlertSample, AlertThresholds, TelemetryChannel, TelemetryRing,
    ALERT_BIT_LOW_DISK_SPACE, HISTORY_CAPACITY,
};
use crate::url::{clean_url, CleanUrlStatus};
use crate::windows::{
    dock_cycle_next_index, edge_snap_zone, move_frame_between_displays, snap_frame, Rect, SnapZone,
};

const DEFAULT_BASE_SEED: u64 = 0x5EED_2E05_0002_0000;
const SEEDS_PER_SUITE: u64 = 10_000;

struct Rng(u64);

impl Rng {
    fn new(seed: u64) -> Self {
        Self(seed)
    }

    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn next_bool(&mut self) -> bool {
        (self.next_u64() & 1) == 1
    }

    fn next_usize(&mut self, bound: usize) -> usize {
        if bound == 0 {
            0
        } else {
            (self.next_u64() as usize) % bound
        }
    }

    fn next_i32(&mut self) -> i32 {
        match self.next_u64() % 12 {
            0 => i32::MIN,
            1 => -1,
            2 => 0,
            3 => 1,
            4 => 8,
            5 => i32::MAX,
            _ => self.next_u64() as i32,
        }
    }

    fn next_adv_f64(&mut self) -> f64 {
        match self.next_u64() % 22 {
            0 => 0.0,
            1 => -0.0,
            2 => f64::NAN,
            3 => f64::INFINITY,
            4 => f64::NEG_INFINITY,
            5 => f64::MIN_POSITIVE,
            6 => f64::MIN_POSITIVE / 2.0,
            7 => 1e-200,
            8 => -1e-200,
            9 => 1e200,
            10 => -1e200,
            11 => 1e308,
            12 => -1e308,
            13 => f64::MAX,
            14 => -f64::MAX,
            15 => 1e13,
            16 => -1e13,
            _ => {
                let raw = (self.next_u64() as f64) / (u64::MAX as f64);
                (raw * 4000.0) - 2000.0
            }
        }
    }

    fn next_rect(&mut self) -> Rect {
        Rect {
            x: self.next_adv_f64(),
            y: self.next_adv_f64(),
            width: self.next_adv_f64(),
            height: self.next_adv_f64(),
        }
    }

    fn next_valid_rect(&mut self) -> Rect {
        let x = ((self.next_u64() % 4000) as f64) - 2000.0;
        let y = ((self.next_u64() % 4000) as f64) - 2000.0;
        let w = 100.0 + ((self.next_u64() % 3800) as f64);
        let h = 100.0 + ((self.next_u64() % 2200) as f64);
        Rect { x, y, width: w, height: h }
    }

    fn next_token_string(&mut self, alphabet: &[&str], max_parts: usize) -> String {
        let count = 1 + self.next_usize(max_parts);
        let mut out = String::new();
        for _ in 0..count {
            out.push_str(alphabet[self.next_usize(alphabet.len())]);
        }
        out
    }
}

fn seed_range() -> (u64, u64) {
    if let Ok(raw) = std::env::var("ZEUS_FUZZ_SEED") {
        if let Ok(s) = raw.trim().parse::<u64>() {
            return (s, 1);
        }
    }
    (DEFAULT_BASE_SEED, SEEDS_PER_SUITE)
}

#[test]
fn fuzz_10000_calc_and_unit_converter() {
    // Explicit counterexample regressions first.
    let comma_sum = evaluate_math("1,000 + 1").expect("1,000 + 1 should evaluate");
    assert!((comma_sum.value - 1001.0).abs() < 1e-9);

    let min_fn = evaluate_math("min(5,100)").expect("min(5,100) should evaluate");
    assert!((min_fn.value - 5.0).abs() < 1e-9);

    let pct_sub = evaluate_math("50% - 1").expect("50% - 1 should evaluate");
    assert!((pct_sub.value - (-0.5)).abs() < 1e-9);

    let neg_pow = evaluate_math("-2^2").expect("-2^2 should evaluate");
    assert!((neg_pow.value - (-4.0)).abs() < 1e-9);

    let in_arrow_cm = convert_unit("10 in -> cm").expect("10 in -> cm should convert");
    assert!((in_arrow_cm.value - 25.4).abs() < 1e-6);

    let in_in_cm = convert_unit("10 in in cm").expect("10 in in cm should convert");
    assert!((in_in_cm.value - 25.4).abs() < 1e-6);

    assert!(evaluate_math("1e200 * 1e200").is_none());
    assert!(evaluate_math(&"1+".repeat(200)).is_none());
    assert_eq!(format_number(-0.0), "0");
    assert!(format_number(1e16).contains('e'));
    assert!(format_number(1e-7).contains('e'));

    const TOKENS: &[&str] = &[
        "0", "1", "2", "5", "10", "100", "1,000", "1e200", "1e-200", ".", "+", "-", "*", "/", "%",
        "^", "(", ")", ",", " ", "min(", "max(", "sqrt(", "sin(", "log(", "pi", "e", " to ",
        " in ", " -> ", "in", "cm", "km", "mi", "f", "c", "gb", "mb", "kg", "lb", "😀", "\0",
        "\n", "NaN", "inf",
    ];

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let expr = rng.next_token_string(TOKENS, 18);

        if let Some(res) = evaluate_query(&expr) {
            assert!(res.value.is_finite(), "ZEUS_FUZZ_SEED={seed} expr={expr:?} val={}", res.value);
            assert_ne!(res.formatted, "-0", "ZEUS_FUZZ_SEED={seed} expr={expr:?}");
            assert!(!res.formatted.is_empty(), "ZEUS_FUZZ_SEED={seed} expr={expr:?}");
        }
        if let Some(res) = evaluate_math(&expr) {
            assert!(res.value.is_finite(), "ZEUS_FUZZ_SEED={seed} math expr={expr:?}");
            assert_ne!(res.formatted, "-0", "ZEUS_FUZZ_SEED={seed} math expr={expr:?}");
        }
        if let Some(res) = convert_unit(&expr) {
            assert!(res.value.is_finite(), "ZEUS_FUZZ_SEED={seed} unit expr={expr:?}");
            assert_ne!(res.formatted, "-0", "ZEUS_FUZZ_SEED={seed} unit expr={expr:?}");
        }

        let v = rng.next_adv_f64();
        let f = format_number(v);
        assert_ne!(f, "-0", "ZEUS_FUZZ_SEED={seed} format_number({v})");
    }
}

#[test]
fn fuzz_10000_url_cleaner() {
    // Explicit counterexample regressions.
    let spoof = clean_url("https://amazon.evil.com/dp/B012345678?utm_source=x&keep=1");
    assert!(
        spoof.cleaned.contains("amazon.evil.com") && spoof.cleaned.contains("keep=1"),
        "amazon.evil.com must not be rewritten by Amazon dp cleaner: {:?}",
        spoof
    );

    let js_redirect = clean_url("https://l.facebook.com/l.php?u=javascript%3Aalert(1)");
    assert!(
        !js_redirect.cleaned.to_ascii_lowercase().starts_with("javascript:"),
        "redirect unwrap must refuse javascript: {:?}",
        js_redirect
    );

    let ctrl = clean_url("https://example.com/\r\nSet-Cookie:evil=1");
    assert_eq!(ctrl.status, CleanUrlStatus::NotUrl);

    let non_ascii_scheme = clean_url("😀://example.com/?utm_source=x");
    assert_eq!(non_ascii_scheme.status, CleanUrlStatus::NotUrl);

    let bad_utf8_redir = clean_url("https://www.google.com/url?q=https%3A%2F%2Fexample.com%2F%FF%FE");
    assert!(!bad_utf8_redir.cleaned.is_empty());

    let userinfo = clean_url("https://amazon.com@evil.com/dp/B012345678?keep=1");
    assert!(
        userinfo.cleaned.contains("keep=1"),
        "userinfo spoof amazon.com@evil.com must not trigger Amazon cleanup: {:?}",
        userinfo
    );

    const PARTS: &[&str] = &[
        "https://",
        "http://",
        "javascript:",
        "file://",
        "ftp://",
        "😀://",
        "user:pass@",
        "amazon.com@",
        "www.amazon.com",
        "amazon.evil.com",
        "l.facebook.com",
        "www.google.com",
        "[::1]:8080",
        "example.com:443",
        "/dp/B012345678",
        "/url",
        "/l.php",
        "/path",
        "?",
        "&",
        "#frag",
        "utm_source=a",
        "fbclid=123",
        "gclid=abc",
        "keep=1",
        "u=https%3A%2F%2Fexample.com%2F%3Futm_medium%3Dx",
        "q=https%3A%2F%2Fl.facebook.com%2Fl.php%3Fu%3Djavascript%253Aalert(1)",
        "%FF%FE",
        "\r\n",
        "\0",
        " ",
    ];

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let raw = rng.next_token_string(PARTS, 12);
        let res = clean_url(&raw);
        if res.status != CleanUrlStatus::NotUrl {
            let lower = res.cleaned.to_ascii_lowercase();
            assert!(
                lower.starts_with("http://") || lower.starts_with("https://"),
                "ZEUS_FUZZ_SEED={seed} raw={raw:?} produced non-http cleaned={:?}",
                res.cleaned
            );
            assert!(
                !res.cleaned.bytes().any(|b| b < 0x20 || b == 0x7f),
                "ZEUS_FUZZ_SEED={seed} raw={raw:?} control byte in {:?}",
                res.cleaned
            );
        }
    }
}

#[test]
fn fuzz_10000_fan_controller_thermal_safety() {
    // Explicit counterexample regressions.
    let mut m = FanControllerMachine::default();
    m.configure(FanControlMode::Curve, 2000.0, 2.0, 95.0, 15.0);
    m.set_curve(&[CurvePoint { temp_c: f64::NAN, fraction: 0.5 }]);
    let empty_eval = m.eval(60.0, 1.0, 1200.0, 5000.0);
    assert!(empty_eval.release_to_auto, "empty/all-NaN curve must fail safe to Auto");

    // Safety latch must NOT clear on impossible <= 0C SMC sentinel.
    m.set_curve(&[
        CurvePoint { temp_c: 40.0, fraction: 0.2 },
        CurvePoint { temp_c: 80.0, fraction: 0.9 },
    ]);
    let tripped = m.eval(96.0, 1.0, 1200.0, 5000.0);
    assert!(tripped.safety_tripped && tripped.release_to_auto);
    let sentinel = m.eval(0.0, 1.0, 1200.0, 5000.0);
    assert!(sentinel.safety_tripped && sentinel.release_to_auto, "0C sentinel must not clear safety latch");
    let neg_sentinel = m.eval(-5.0, 1.0, 1200.0, 5000.0);
    assert!(neg_sentinel.safety_tripped && neg_sentinel.release_to_auto);

    // Duplicate temps keep max fraction (safest cooling).
    let mut dup = FanControllerMachine::default();
    dup.configure(FanControlMode::Curve, 2000.0, 0.0, 95.0, 15.0);
    dup.set_curve(&[
        CurvePoint { temp_c: 60.0, fraction: 0.2 },
        CurvePoint { temp_c: 60.0, fraction: 0.9 },
    ]);
    let d_res = dup.eval(60.0, 0.5, 1000.0, 5000.0);
    assert!(!d_res.release_to_auto && d_res.fraction >= 0.89);

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let mut fan = FanControllerMachine::default();

        for _ in 0..8 {
            if rng.next_bool() {
                fan.configure(
                    FanControlMode::from_i32(rng.next_i32()),
                    rng.next_adv_f64(),
                    rng.next_adv_f64(),
                    rng.next_adv_f64(),
                    rng.next_adv_f64(),
                );
            }
            if rng.next_bool() {
                let n = rng.next_usize(14);
                let mut pts = Vec::with_capacity(n);
                for _ in 0..n {
                    pts.push(CurvePoint {
                        temp_c: rng.next_adv_f64(),
                        fraction: rng.next_adv_f64(),
                    });
                }
                fan.set_curve(&pts);
            }
            if rng.next_usize(8) == 0 {
                fan.reset();
            }

            let temp_c = rng.next_adv_f64();
            let age_s = rng.next_adv_f64();
            let min_rpm = rng.next_adv_f64();
            let max_rpm = rng.next_adv_f64();
            let r = fan.eval(temp_c, age_s, min_rpm, max_rpm);

            assert!(r.target_rpm.is_finite(), "ZEUS_FUZZ_SEED={seed} non-finite rpm={}", r.target_rpm);
            assert!(
                r.fraction.is_finite() && (0.0..=1.0).contains(&r.fraction),
                "ZEUS_FUZZ_SEED={seed} bad fraction={}",
                r.fraction
            );
            assert!(r.target_rpm >= 0.0, "ZEUS_FUZZ_SEED={seed} negative rpm={}", r.target_rpm);

            if !r.release_to_auto && min_rpm.is_finite() && max_rpm.is_finite() {
                let a = min_rpm.clamp(0.0, 20_000.0);
                let b = max_rpm.clamp(0.0, 20_000.0);
                let lo = a.min(b);
                let hi = a.max(b);
                assert!(
                    r.target_rpm >= lo - 1e-6 && r.target_rpm <= hi + 1e-6,
                    "ZEUS_FUZZ_SEED={seed} rpm={} out of [{}, {}]",
                    r.target_rpm,
                    lo,
                    hi
                );
            }
            if r.safety_tripped {
                assert!(r.release_to_auto, "ZEUS_FUZZ_SEED={seed} safety_tripped without release_to_auto");
            }
        }
    }
}

#[test]
fn fuzz_10000_telemetry_ring_and_alerts() {
    // Explicit counterexample: 100%-full disk (disk_free_bytes == 0 && disk_total_bytes > 0).
    let mut engine = AlertEngine::default();
    engine.set_thresholds(AlertThresholds {
        sustained_samples: 1,
        cooldown_s: 10.0,
        disk_low_bytes: 5_000_000_000,
        ..AlertThresholds::default()
    });
    let full_disk = AlertSample {
        cpu_percent: 0.0,
        gpu_percent: 0.0,
        fan_rpm: 0.0,
        temp_c: 40.0,
        memory_percent: 30.0,
        memory_pressure_level: 0,
        disk_free_bytes: 0,
        disk_total_bytes: 500_000_000_000,
        network_online: true,
    };
    let mask = engine.evaluate(full_disk, true, 100.0);
    assert_ne!(mask & ALERT_BIT_LOW_DISK_SPACE, 0, "0 free bytes on non-empty disk must trigger low disk alert");

    // Backward clock jump must still allow future firing.
    let mask_back = engine.evaluate(full_disk, true, 1.0);
    let _ = mask_back;
    let mask_after = engine.evaluate(full_disk, true, 20.0);
    assert_ne!(mask_after & ALERT_BIT_LOW_DISK_SPACE, 0, "backward clock jump must not suppress alerts");

    let (base, count) = seed_range();
    let channels = [
        TelemetryChannel::Cpu,
        TelemetryChannel::Gpu,
        TelemetryChannel::Memory,
        TelemetryChannel::Temperature,
        TelemetryChannel::FanRpm,
        TelemetryChannel::NetDown,
        TelemetryChannel::NetUp,
    ];
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let mut ring = TelemetryRing::default();
        let mut alerts = AlertEngine::default();

        alerts.set_thresholds(AlertThresholds {
            cpu_percent: rng.next_adv_f64(),
            gpu_percent: rng.next_adv_f64(),
            fan_rpm: rng.next_adv_f64(),
            temp_c: rng.next_adv_f64(),
            memory_percent: rng.next_adv_f64(),
            disk_low_bytes: rng.next_u64(),
            cooldown_s: rng.next_adv_f64(),
            sustained_samples: (rng.next_u64() % 10) as u32,
        });

        for _ in 0..8 {
            ring.push_sample(
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_u64(),
                rng.next_u64(),
            );
            let sample = AlertSample {
                cpu_percent: rng.next_adv_f64(),
                gpu_percent: rng.next_adv_f64(),
                fan_rpm: rng.next_adv_f64(),
                temp_c: rng.next_adv_f64(),
                memory_percent: rng.next_adv_f64(),
                memory_pressure_level: rng.next_i32(),
                disk_free_bytes: rng.next_u64(),
                disk_total_bytes: rng.next_u64(),
                network_online: rng.next_bool(),
            };
            let _ = alerts.evaluate(sample, rng.next_bool(), rng.next_adv_f64());
        }

        let mut buf = [0.0f64; HISTORY_CAPACITY + 4];
        for ch in channels {
            let n = ring.copy_history(ch, &mut buf);
            assert!(n <= HISTORY_CAPACITY, "ZEUS_FUZZ_SEED={seed} history overflow n={n}");
            for &v in &buf[..n] {
                assert!(v.is_finite(), "ZEUS_FUZZ_SEED={seed} non-finite telemetry value={v}");
            }
        }
        let _ = ring.session_down_bytes();
        let _ = ring.session_up_bytes();
    }
}

#[test]
fn fuzz_10000_window_geometry_invariants() {
    assert_eq!(dock_cycle_next_index(5, usize::MAX), ((usize::MAX % 5) + 1) % 5);
    assert_eq!(dock_cycle_next_index(0, 0), 0);

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);

        let zone = SnapZone::from_i32(rng.next_i32());
        let vis = rng.next_rect();
        let gap = rng.next_adv_f64();
        let snapped = snap_frame(zone, vis, gap);
        assert!(
            snapped.x.is_finite()
                && snapped.y.is_finite()
                && snapped.width.is_finite()
                && snapped.height.is_finite(),
            "ZEUS_FUZZ_SEED={seed} non-finite snapped={:?}",
            snapped
        );

        let valid_vis = rng.next_valid_rect();
        let snapped_valid = snap_frame(zone, valid_vis, gap);
        assert!(
            snapped_valid.x.is_finite()
                && snapped_valid.y.is_finite()
                && snapped_valid.width.is_finite()
                && snapped_valid.height.is_finite()
                && snapped_valid.width >= 0.0
                && snapped_valid.height >= 0.0,
            "ZEUS_FUZZ_SEED={seed} invalid snapped_valid={:?}",
            snapped_valid
        );

        let _ = edge_snap_zone(
            rng.next_adv_f64(),
            rng.next_adv_f64(),
            vis,
            rng.next_adv_f64(),
            rng.next_adv_f64(),
        );

        let moved = move_frame_between_displays(rng.next_rect(), rng.next_rect(), rng.next_rect());
        assert!(
            moved.x.is_finite()
                && moved.y.is_finite()
                && moved.width.is_finite()
                && moved.height.is_finite(),
            "ZEUS_FUZZ_SEED={seed} non-finite moved={:?}",
            moved
        );

        let cnt = match rng.next_u64() % 5 {
            0 => 0,
            1 => 1,
            2 => usize::MAX,
            _ => (rng.next_u64() % 100) as usize,
        };
        let cur = match rng.next_u64() % 4 {
            0 => usize::MAX,
            _ => rng.next_u64() as usize,
        };
        let next = dock_cycle_next_index(cnt, cur);
        if cnt > 0 {
            assert!(next < cnt, "ZEUS_FUZZ_SEED={seed} dock_cycle next={next} >= cnt={cnt}");
        } else {
            assert_eq!(next, 0);
        }
    }
}

#[test]
fn fuzz_10000_input_state_machines() {
    // Explicit counterexamples:
    // 1. smooth_scroll && reduce_motion applies smooth_speed.
    let mut cfg = ScrollConfig::default();
    cfg.smooth_scroll = true;
    cfg.smooth_speed = 2.5;
    cfg.reduce_motion = true;
    let out = transform_scroll(2.0, 0.0, false, 0, cfg);
    assert!((out.delta_y - 5.0).abs() < 1e-9, "reduce_motion must apply smooth_speed");

    // 2. SmoothScroll2D step(dt <= 0 / NaN) preserves pending impulse.
    let mut sm = SmoothScroll2D::default();
    assert!(sm.add_impulse(2.0, 0.0, false).is_none());
    assert!(sm.is_active());
    assert_eq!(sm.step(f64::NAN), (0.0, 0.0));
    assert_eq!(sm.step(0.0), (0.0, 0.0));
    assert_eq!(sm.step(-1.0), (0.0, 0.0));
    assert!(sm.is_active(), "invalid dt must not erase pending smooth scroll");

    // 3. QuitProtectionMachine clears hold_started_at on mode switch.
    let mut qp = QuitProtectionMachine::default();
    let _ = qp.on_key_down(12, false, MOD_COMMAND, 10.0, QuitProtectMode::Hold, 500.0, 500.0, MOD_OPTION);
    let _ = qp.on_key_down(12, false, MOD_COMMAND, 10.1, QuitProtectMode::DoublePress, 500.0, 500.0, MOD_OPTION);
    let tick = qp.tick_hold(11.0, 500.0);
    assert_eq!(tick.action, 0, "mode switch must clear stale hold_started_at");

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);

        let cfg = ScrollConfig {
            reverse_vertical: rng.next_bool(),
            reverse_horizontal: rng.next_bool(),
            linear_scroll: rng.next_bool(),
            linear_lines: rng.next_adv_f64(),
            sideways_modifier_mask: (rng.next_u64() & 0xF) as u32,
            smooth_scroll: rng.next_bool(),
            smooth_speed: rng.next_adv_f64(),
            smooth_response: rng.next_adv_f64(),
            reduce_motion: rng.next_bool(),
            excluded_app: rng.next_bool(),
        };
        let sc = transform_scroll(
            rng.next_adv_f64(),
            rng.next_adv_f64(),
            rng.next_bool(),
            (rng.next_u64() & 0xF) as u32,
            cfg,
        );
        assert!(
            sc.delta_y.is_finite()
                && sc.delta_x.is_finite()
                && sc.delta_y.abs() <= 1e6
                && sc.delta_x.abs() <= 1e6,
            "ZEUS_FUZZ_SEED={seed} bad scroll={:?}",
            sc
        );
        let z = scroll_zoom_step(
            rng.next_adv_f64(),
            rng.next_bool(),
            (rng.next_u64() & 0xF) as u32,
            (rng.next_u64() & 0xF) as u32,
            rng.next_bool(),
        );
        assert!((-1..=1).contains(&z));

        let mut smooth = SmoothScroll2D::default();
        smooth.configure(rng.next_adv_f64(), rng.next_adv_f64());
        if let Some((py, px)) = smooth.add_impulse(rng.next_adv_f64(), rng.next_adv_f64(), rng.next_bool()) {
            assert!(py.is_finite() && px.is_finite() && py.abs() <= 1e6 && px.abs() <= 1e6);
        }
        let (dy, dx) = smooth.step(rng.next_adv_f64());
        assert!(dy.is_finite() && dx.is_finite(), "ZEUS_FUZZ_SEED={seed} non-finite smooth step");

        let mut mb = MultiButtonDebounce::default();
        let btn = (rng.next_u64() % 16) as u8;
        let _ = mb.on_down(btn, rng.next_adv_f64(), rng.next_adv_f64());
        let _ = mb.on_up(btn);

        let mut kb = KeyDebounce::default();
        let _ = kb.should_drop(
            (rng.next_u64() % 256) as u16,
            rng.next_bool(),
            rng.next_adv_f64(),
            rng.next_adv_f64(),
        );

        let mut sk = SuperKeyMachine::default();
        let _ = sk.on_trigger_down(rng.next_adv_f64(), rng.next_bool());
        let _ = sk.on_other_key_down(rng.next_bool());
        let _ = sk.on_trigger_up(rng.next_adv_f64(), rng.next_bool());

        let mut qm = QuitProtectionMachine::default();
        let mode = match rng.next_u64() % 3 {
            0 => QuitProtectMode::Hold,
            1 => QuitProtectMode::DoublePress,
            _ => QuitProtectMode::ExtraModifier,
        };
        let v1 = qm.on_key_down(
            12,
            rng.next_bool(),
            (rng.next_u64() & 0xF) as u32,
            rng.next_adv_f64(),
            mode,
            rng.next_adv_f64(),
            rng.next_adv_f64(),
            MOD_SHIFT,
        );
        assert!(v1.progress.is_finite() && (0.0..=1.0).contains(&v1.progress));
        let v2 = qm.tick_hold(rng.next_adv_f64(), rng.next_adv_f64());
        assert!(v2.progress.is_finite() && (0.0..=1.0).contains(&v2.progress));
        qm.on_key_up(12);

        let mut bg = ButtonGestureMachine::default();
        bg.on_down(btn, rng.next_adv_f64(), rng.next_adv_f64());
        let _ = bg.on_drag(btn, rng.next_adv_f64(), rng.next_adv_f64(), rng.next_adv_f64());
        let _ = bg.on_up(btn);

        let mut ffm = FocusFollowsMouseMachine::default();
        let _ = ffm.update(rng.next_u64() % 5, rng.next_adv_f64(), rng.next_adv_f64(), rng.next_bool());

        let mut sr = SnippetRingBuffer::default();
        for _ in 0..8 {
            if let Some(ch) = char::from_u32((rng.next_u64() % 128) as u32) {
                sr.push(ch);
            }
        }
        let _ = sr.match_longest_iter(["", ";sig", "addr", "😀"].into_iter());
    }
}

#[test]
fn fuzz_10000_agents_and_emoji() {
    // Explicit counterexample: spoofed JSON key inside a string value must NOT be parsed as tokens.
    let spoofed = r#"{"timestamp":"2026-12-01T00:00:00Z","model":"gpt-5","message":"fake \"input_tokens\": 999999","input_tokens":12,"output_tokens":3}"#;
    let parsed = parse_agent_logs(AgentProviderKind::OpenCode, spoofed);
    assert_eq!(parsed.len(), 1);
    assert_eq!(parsed[0].input_tokens, 12);
    assert_eq!(parsed[0].output_tokens, 3);

    // Cache-only record with empty timestamp must still be preserved.
    let cache_only = r#"{"model":"claude-sonnet","cache_read_input_tokens":4200}"#;
    let parsed_cache = parse_agent_logs(AgentProviderKind::Cursor, cache_only);
    assert_eq!(parsed_cache.len(), 1);
    assert_eq!(parsed_cache[0].cache_read_tokens, 4200);

    // Emoji limit == 0 returns empty.
    assert!(search_emoji("fire", 0).is_empty());
    assert!(search_emoji_tsv("fire", 0).is_empty());

    const JSON_FRAGMENTS: &[&str] = &[
        "{", "}", "[", "]", "\"", "\\\"", "\\n", "\\u0041", "\\uZZZZ", ":", ",", " ", "\n",
        "\"timestamp\":\"2026-12-01T10:00:00Z\"",
        "\"model\":\"claude-opus\"",
        "\"project\":\"zeus\"",
        "\"input_tokens\":42",
        "\"output_tokens\":99999999999999999999999999999",
        "\"cache_read_tokens\":10",
        "\"cache_creation_input_tokens\":5",
        "\"prompt\":\"fake \\\"input_tokens\\\": 999999\"",
        "\"text\":\"tab\there\nline\"",
        "null",
        "true",
        "-5",
    ];
    const EMOJI_FRAGMENTS: &[&str] = &[
        "fire", "rocket", "heart", "smile", " ", "😀", "a", "z", "\t", "\n", "123", "!",
    ];

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let provider = match rng.next_u64() % 3 {
            0 => AgentProviderKind::OpenCode,
            1 => AgentProviderKind::Copilot,
            _ => AgentProviderKind::Cursor,
        };
        let log_text = rng.next_token_string(JSON_FRAGMENTS, 16);
        let tsv = parse_agent_logs_tsv(provider, &log_text);
        for line in tsv.lines() {
            assert_eq!(
                line.split('\t').count(),
                7,
                "ZEUS_FUZZ_SEED={seed} malformed TSV row: {line:?}"
            );
        }

        let q = rng.next_token_string(EMOJI_FRAGMENTS, 12);
        let limit = match rng.next_u64() % 6 {
            0 => 0,
            1 => 1,
            2 => 5,
            3 => usize::MAX,
            _ => rng.next_usize(40),
        };
        let results = search_emoji(&q, limit);
        assert!(results.len() <= limit, "ZEUS_FUZZ_SEED={seed} emoji limit exceeded");
        let etsv = search_emoji_tsv(&q, limit);
        if limit == 0 {
            assert!(etsv.is_empty());
        } else {
            for line in etsv.lines() {
                assert_eq!(line.split('\t').count(), 3, "ZEUS_FUZZ_SEED={seed} bad emoji tsv");
            }
        }
    }
}

#[test]
fn fuzz_scanner_confinement_and_symlinks() {
    let base = std::env::temp_dir().join(format!(
        "zeus-utils-scanner-fuzz-{}-{}",
        std::process::id(),
        DEFAULT_BASE_SEED
    ));
    let _ = fs::remove_dir_all(&base);
    let home = base.join("home");
    let outside = base.join("outside_secret");
    fs::create_dir_all(home.join("Library/Caches/com.example.old")).unwrap();
    fs::create_dir_all(home.join("Library/Containers/com.example.Installed")).unwrap();
    fs::create_dir_all(home.join("Library/Application Support/Telegram Desktop/tdata/user_data"))
        .unwrap();
    fs::create_dir_all(&outside).unwrap();

    let secret_file = outside.join("secret.bin");
    fs::write(&secret_file, vec![0xAAu8; 4096]).unwrap();
    fs::write(home.join("Library/Caches/com.example.old/cache.dat"), vec![1u8; 1024]).unwrap();
    fs::write(
        home.join("Library/Containers/com.example.Installed/data.bin"),
        vec![2u8; 2048],
    )
    .unwrap();
    fs::write(
        home.join("Library/Application Support/Telegram Desktop/tdata/user_data/photo.jpg"),
        vec![3u8; 3072],
    )
    .unwrap();

    #[cfg(unix)]
    {
        use std::os::unix::fs::symlink;
        // 1. Direct symlink inside Caches pointing outside home.
        let _ = symlink(&outside, home.join("Library/Caches/com.evil.escape"));
        // 2. Symlink nested inside a scanned cache dir pointing to secret file.
        let _ = symlink(&secret_file, home.join("Library/Caches/com.example.old/escape_link"));
        // 3. Symlink inside messaging downloads pointing outside.
        let _ = symlink(
            &secret_file,
            home.join("Library/Application Support/Telegram Desktop/tdata/user_data/evil_link"),
        );
    }

    let home_str = home.to_string_lossy().to_string();

    // dir_size_bytes must NEVER follow escape_link or escape outside home.
    let old_size = dir_size_bytes(&home.join("Library/Caches/com.example.old"), &home_str);
    assert_eq!(old_size, 1024, "dir_size_bytes must ignore symlinked outside files");
    assert_eq!(dir_size_bytes(&outside, &home_str), 0, "outside path must return 0");
    assert_eq!(
        dir_size_bytes(&home.join("Library/Caches/com.evil.escape"), &home_str),
        0,
        "symlink dir escape must return 0"
    );

    // Case-insensitive installed bundle ID normalization: COM.EXAMPLE.INSTALLED must NOT be orphaned.
    let mut installed = HashSet::new();
    installed.insert("COM.EXAMPLE.INSTALLED".to_string());
    let cleaner = scan_cleaner(&home_str, &installed, 0, u64::MAX / 2);
    for entry in &cleaner {
        assert!(
            !entry.path.contains("outside_secret") && !entry.path.contains("com.evil.escape"),
            "cleaner leaked symlink escape: {:?}",
            entry
        );
        assert!(
            !entry.path.contains("com.example.Installed"),
            "case-insensitive installed container falsely marked orphan: {:?}",
            entry
        );
    }

    // Dotfile / wildcard / system bundle IDs must be rejected by scan_app_leftovers.
    for dangerous in ["", ".", "..", ".ssh", ".Trash", "com", "org", "apple", "com.apple.Finder"] {
        assert!(
            scan_app_leftovers(&home_str, dangerous, dangerous, u64::MAX / 2).is_empty(),
            "dangerous bundle_id {dangerous:?} must yield zero leftovers"
        );
    }

    // Messaging downloads must never report symlinked outside files.
    let msgs = scan_messaging_downloads(&home_str, 0, 1, u64::MAX / 2);
    for entry in &msgs {
        assert!(
            !entry.path.contains("outside_secret") && !entry.path.contains("evil_link"),
            "messaging scanner leaked symlink target: {:?}",
            entry
        );
    }

    // JSON serialization must escape special characters safely.
    let json = entries_to_json(&cleaner, "category");
    assert!(json.starts_with('[') && json.ends_with(']'));

    // Intermediate symlinked Library/Caches directory must be refused completely.
    #[cfg(unix)]
    {
        use std::os::unix::fs::symlink;
        let home2 = base.join("home_symlink_lib");
        fs::create_dir_all(home2.join("Library")).unwrap();
        let _ = symlink(&outside, home2.join("Library/Caches"));
        let home2_str = home2.to_string_lossy().to_string();
        assert_eq!(dir_size_bytes(&home2.join("Library/Caches"), &home2_str), 0);
        assert!(scan_cleaner(&home2_str, &installed, 0, u64::MAX / 2).is_empty());
    }

    let _ = fs::remove_dir_all(&base);
}

#[test]
fn fuzz_10000_c_abi_ffi_boundary() {
    // Explicit null-pointer & miss-zeroing checks.
    unsafe {
        let mut out_chars: i32 = 999;
        let sr = zeus_utils_snippet_ring_new();
        assert_eq!(zeus_utils_snippet_ring_match(sr, ptr::null(), 10, &mut out_chars), -1);
        assert_eq!(out_chars, 0, "snippet_ring_match must zero out_chars on miss");
        zeus_utils_snippet_ring_free(sr);

        assert_eq!(zeus_utils_dock_cycle_next(5, -1), 0);
        assert_eq!(zeus_utils_dock_cycle_next(5, i32::MIN), 0);

        // Fan curve with 10 leading NaNs followed by valid points must NOT drop valid points.
        let fan = zeus_utils_fan_new();
        zeus_utils_fan_configure(fan, 2, 2000.0, 0.0, 95.0, 15.0);
        let mut pts: [ZeusFanCurvePoint; 12] =
            core::array::from_fn(|_| ZeusFanCurvePoint { temp_c: f64::NAN, fraction: f64::NAN });
        pts[10] = ZeusFanCurvePoint { temp_c: 40.0, fraction: 0.3 };
        pts[11] = ZeusFanCurvePoint { temp_c: 80.0, fraction: 0.9 };
        zeus_utils_fan_set_curve(fan, pts.as_ptr(), pts.len());
        let ev = zeus_utils_fan_eval(fan, 60.0, 0.5, 1000.0, 5000.0);
        assert_eq!(ev.release_to_auto, 0, "valid points after >8 NaNs must survive");
        zeus_utils_fan_free(fan);

        // Free invalid ZeusOwnedBytes safely (no UB).
        zeus_utils_bytes_free(ZeusOwnedBytes { ptr: ptr::null_mut(), len: 10, cap: 10 });
        zeus_utils_bytes_free(ZeusOwnedBytes { ptr: 1 as *mut u8, len: 0, cap: 0 });
    }

    let (base, count) = seed_range();
    let fan = zeus_utils_fan_new();
    let ring = zeus_utils_telemetry_ring_new();
    let alerts = zeus_utils_alert_engine_new();
    let smooth = zeus_utils_smooth_new();
    let sr = zeus_utils_snippet_ring_new();

    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);

        // Random bytes (including invalid UTF-8) across string-taking FFI functions.
        let mut raw = [0u8; 32];
        let len = rng.next_usize(raw.len() + 1);
        for b in &mut raw[..len] {
            *b = (rng.next_u64() & 0xFF) as u8;
        }
        let cap = rng.next_usize(24);
        let mut out = [0u8; 24];
        let mut written: usize = 0;
        let mut out_val: f64 = 0.0;
        let mut stripped: usize = 0;

        unsafe {
            let ok = zeus_utils_calc_eval(
                raw.as_ptr(),
                len,
                out.as_mut_ptr(),
                cap,
                &mut written,
                &mut out_val,
            );
            assert!(written <= cap, "ZEUS_FUZZ_SEED={seed} calc overflow written={written} cap={cap}");
            assert!(std::str::from_utf8(&out[..written]).is_ok(), "ZEUS_FUZZ_SEED={seed} invalid UTF-8 calc");
            if ok != 0 {
                assert!(out_val.is_finite(), "ZEUS_FUZZ_SEED={seed} non-finite calc FFI value");
            }

            let _ = zeus_utils_clean_url(
                raw.as_ptr(),
                len,
                out.as_mut_ptr(),
                cap,
                &mut written,
                &mut stripped,
            );
            assert!(written <= cap && std::str::from_utf8(&out[..written]).is_ok());

            let ew = zeus_utils_emoji_search(raw.as_ptr(), len, rng.next_usize(10), out.as_mut_ptr(), cap);
            assert!(ew <= cap && std::str::from_utf8(&out[..ew]).is_ok());

            let aw = zeus_utils_parse_agent_logs(
                rng.next_i32(),
                raw.as_ptr(),
                len,
                out.as_mut_ptr(),
                cap,
            );
            assert!(aw <= cap && std::str::from_utf8(&out[..aw]).is_ok());

            zeus_utils_snippet_ring_push(sr, rng.next_u64() as u32);
            let mut out_chars = 777;
            let idx = zeus_utils_snippet_ring_match(sr, raw.as_ptr(), len, &mut out_chars);
            if idx < 0 {
                assert_eq!(out_chars, 0);
            }

            zeus_utils_smooth_configure(smooth, rng.next_adv_f64(), rng.next_adv_f64());
            let st1 = zeus_utils_smooth_add(smooth, rng.next_adv_f64(), rng.next_adv_f64(), rng.next_i32());
            assert!(st1.delta_y.is_finite() && st1.delta_x.is_finite());
            let st2 = zeus_utils_smooth_step(smooth, rng.next_adv_f64());
            assert!(st2.delta_y.is_finite() && st2.delta_x.is_finite());

            zeus_utils_fan_configure(
                fan,
                rng.next_i32(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
            );
            let fe = zeus_utils_fan_eval(
                fan,
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
            );
            assert!(fe.target_rpm.is_finite() && fe.fraction.is_finite());

            zeus_utils_telemetry_ring_push(
                ring,
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_adv_f64(),
                rng.next_u64(),
                rng.next_u64(),
            );
            let mut hist = [0.0f64; 8];
            let hn = zeus_utils_telemetry_ring_copy(ring, rng.next_i32(), hist.as_mut_ptr(), hist.len());
            assert!(hn <= hist.len());
            for &v in &hist[..hn] {
                assert!(v.is_finite());
            }

            let _ = zeus_utils_alert_engine_eval(
                alerts,
                ZeusAlertSample {
                    cpu_percent: rng.next_adv_f64(),
                    gpu_percent: rng.next_adv_f64(),
                    fan_rpm: rng.next_adv_f64(),
                    temp_c: rng.next_adv_f64(),
                    memory_percent: rng.next_adv_f64(),
                    memory_pressure_level: rng.next_i32(),
                    disk_free_bytes: rng.next_u64(),
                    disk_total_bytes: rng.next_u64(),
                    network_online: rng.next_i32(),
                },
                rng.next_i32(),
                rng.next_adv_f64(),
            );
        }

        // Unused PathBuf check to keep import clean if needed.
        let _ = PathBuf::new();
    }

    unsafe {
        zeus_utils_fan_free(fan);
        zeus_utils_telemetry_ring_free(ring);
        zeus_utils_alert_engine_free(alerts);
        zeus_utils_smooth_free(smooth);
        zeus_utils_snippet_ring_free(sr);
    }
}
