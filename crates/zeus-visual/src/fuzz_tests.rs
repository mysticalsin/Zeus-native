//! 10,000-seed deterministic replay-seed adversarial fuzz suite for `zeus-visual`.
//!
//! Replay any failure immediately via:
//! `ZEUS_FUZZ_SEED=<seed> cargo test --manifest-path crates/zeus-visual/Cargo.toml`

use crate::ffi::*;
use crate::flight::{Flight, Spring};
use crate::ink::{smooth, turn, InkStep, InkTrail};
use crate::showcase::{frame_scale, pixel_size, MAX_PIXEL_DIM};
use crate::Point;

const DEFAULT_BASE_SEED: u64 = 0x5EED_2E05_0001_0000;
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
            4 => 16,
            5 => i32::MAX,
            _ => self.next_u64() as i32,
        }
    }

    fn next_adv_f64(&mut self) -> f64 {
        match self.next_u64() % 20 {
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
            _ => {
                let raw = (self.next_u64() as f64) / (u64::MAX as f64);
                (raw * 4000.0) - 2000.0
            }
        }
    }

    fn next_point(&mut self) -> Point {
        Point::new(self.next_adv_f64(), self.next_adv_f64())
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
fn fuzz_10000_flight_and_spring_invariants() {
    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(i);
        let mut rng = Rng::new(seed);
        let from = rng.next_point();
        let to = rng.next_point();
        let dep = if rng.next_bool() { Some(rng.next_point()) } else { None };
        let reduced = rng.next_bool();
        let dist = rng.next_adv_f64();

        let dur = Flight::duration(dist, reduced);
        assert!(
            dur.is_finite() && (if reduced { dur == 0.0 } else { (0.6..=1.4).contains(&dur) }),
            "ZEUS_FUZZ_SEED={seed} bad duration={dur}"
        );

        let flight = Flight::plan_with_tangent(from, to, dep, reduced);
        assert!(flight.from.x.is_finite() && flight.from.y.is_finite(), "ZEUS_FUZZ_SEED={seed}");
        assert!(flight.control.x.is_finite() && flight.control.y.is_finite(), "ZEUS_FUZZ_SEED={seed}");
        assert!(flight.to.x.is_finite() && flight.to.y.is_finite(), "ZEUS_FUZZ_SEED={seed}");
        assert!(flight.duration.is_finite(), "ZEUS_FUZZ_SEED={seed}");

        for _ in 0..4 {
            let t = rng.next_adv_f64();
            let s = flight.sample(t);
            assert!(
                s.position.x.is_finite()
                    && s.position.y.is_finite()
                    && s.rotation.is_finite()
                    && s.scale.is_finite()
                    && (Flight::SCALE_REST..=Flight::SCALE_PEAK).contains(&s.scale)
                    && s.glow.is_finite()
                    && (Flight::GLOW_REST..=Flight::GLOW_PEAK).contains(&s.glow)
                    && s.progress.is_finite()
                    && (0.0..=1.0).contains(&s.progress),
                "ZEUS_FUZZ_SEED={seed} non-finite/out-of-bounds flight sample"
            );
        }

        let spring = Spring { position: from, velocity: rng.next_point() };
        let stepped = spring.stepped(to, rng.next_adv_f64(), reduced);
        assert!(
            stepped.position.x.is_finite()
                && stepped.position.y.is_finite()
                && stepped.velocity.x.is_finite()
                && stepped.velocity.y.is_finite(),
            "ZEUS_FUZZ_SEED={seed} non-finite spring"
        );

        let c_flight = zeus_visual_flight_tangent(
            from.x,
            from.y,
            to.x,
            to.y,
            i32::from(reduced),
            dep.map(|d| d.x).unwrap_or(0.0),
            dep.map(|d| d.y).unwrap_or(0.0),
            i32::from(dep.is_some()),
        );
        assert!(
            c_flight.from_x.is_finite()
                && c_flight.control_x.is_finite()
                && c_flight.control_y.is_finite()
                && c_flight.duration.is_finite(),
            "ZEUS_FUZZ_SEED={seed} non-finite C flight"
        );
    }
}

#[test]
fn fuzz_10000_ink_trail_turn_and_ffi_invariants() {
    // Regression checks for concrete counterexamples:
    // 1. Scale-invariant 90-degree corner at 1e-200 and 1e200
    for scale in [1e-200_f64, 1.0, 1e200] {
        let deg = turn(Point::ZERO, Point::new(scale, 0.0), Point::new(scale, scale));
        assert!((deg - 90.0).abs() < 1e-9, "scale={scale} deg={deg}");
    }
    // 2. Pause at identical coordinates starts a new stroke instead of dropping
    {
        let mut t = InkTrail::new();
        assert_eq!(t.add(Point::new(10.0, 10.0), 0.0), InkStep::Began);
        assert_eq!(t.add(Point::new(10.0, 10.0), 5.0), InkStep::Began);
        assert_eq!(t.strokes.len(), 2);
        // 3. u32::MAX dropped_points saturates instead of panicking
        t.dropped_points = u32::MAX;
        assert_eq!(t.add(Point::new(f64::NAN, 0.0), 6.0), InkStep::Dropped);
        assert_eq!(t.dropped_points, u32::MAX);
    }

    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(100_000 + i);
        let mut rng = Rng::new(seed);

        let a = rng.next_point();
        let b = rng.next_point();
        let c = rng.next_point();
        let deg = turn(a, b, c);
        assert!(
            deg.is_finite() && (0.0..=180.0).contains(&deg),
            "ZEUS_FUZZ_SEED={seed} bad turn={deg}"
        );

        let mut trail = InkTrail::new();
        let steps = 4 + rng.next_usize(16);
        let mut time = 0.0;
        for _ in 0..steps {
            let p = rng.next_point();
            let t = if rng.next_bool() {
                time += (rng.next_usize(100) as f64) * 0.02;
                time
            } else {
                rng.next_adv_f64()
            };
            let _ = trail.add(p, t);
            if rng.next_usize(8) == 0 {
                trail.end_stroke();
            }
            assert!(trail.strokes.len() <= InkTrail::MAX_STROKES, "ZEUS_FUZZ_SEED={seed}");
            for st in &trail.strokes {
                assert!(st.len() <= InkTrail::MAX_POINTS_PER_STROKE, "ZEUS_FUZZ_SEED={seed}");
            }
        }
        for st in trail.smoothed() {
            for pt in st {
                assert!(pt.x.is_finite() && pt.y.is_finite(), "ZEUS_FUZZ_SEED={seed}");
            }
        }
        let raw_pts = [a, b, c];
        for pt in smooth(&raw_pts) {
            assert!(pt.x.is_finite() && pt.y.is_finite(), "ZEUS_FUZZ_SEED={seed}");
        }

        // C-ABI null & small-buffer bounds safety
        let ink = zeus_visual_ink_new();
        let _ = zeus_visual_ink_add(ink, a.x, a.y, 0.0);
        let _ = zeus_visual_ink_add(ink, b.x, b.y, 0.1);
        let _ = zeus_visual_ink_add(ink, c.x, c.y, 1.0);
        let max_s = (rng.next_usize(6) as i32) - 1;
        let max_p = (rng.next_usize(10) as i32) - 1;
        let mut xs = vec![0.0_f64; max_p.max(0) as usize];
        let mut ys = vec![0.0_f64; max_p.max(0) as usize];
        let mut lens = vec![0_i32; max_s.max(0) as usize];
        let wrote = zeus_visual_ink_smoothed(
            if rng.next_usize(16) == 0 { std::ptr::null_mut() } else { ink },
            if xs.is_empty() { std::ptr::null_mut() } else { xs.as_mut_ptr() },
            if ys.is_empty() { std::ptr::null_mut() } else { ys.as_mut_ptr() },
            if lens.is_empty() { std::ptr::null_mut() } else { lens.as_mut_ptr() },
            max_s,
            max_p,
        );
        assert!(wrote >= 0 && wrote <= max_s.max(0), "ZEUS_FUZZ_SEED={seed} wrote={wrote}");
        let total_pts: i32 = lens.iter().take(wrote as usize).sum();
        assert!(total_pts >= 0 && total_pts <= max_p.max(0), "ZEUS_FUZZ_SEED={seed}");
        zeus_visual_ink_free(ink);
    }
}

#[test]
fn fuzz_10000_showcase_bounds() {
    let (base, count) = seed_range();
    for i in 0..count {
        let seed = base.wrapping_add(200_000 + i);
        let mut rng = Rng::new(seed);
        let w = rng.next_adv_f64();
        let h = rng.next_adv_f64();
        let sc = rng.next_adv_f64();
        let (pw, ph) = pixel_size(w, h, sc);
        assert!(
            (1..=(MAX_PIXEL_DIM as i32)).contains(&pw) && (1..=(MAX_PIXEL_DIM as i32)).contains(&ph),
            "ZEUS_FUZZ_SEED={seed} pixel_size=({pw},{ph})"
        );
        let cp = zeus_visual_pixel_size(w, h, sc);
        assert_eq!((cp.width, cp.height), (pw, ph), "ZEUS_FUZZ_SEED={seed}");

        let iw = rng.next_i32();
        let ih = rng.next_i32();
        let (sx, sy, sr) = frame_scale(iw, ih);
        assert!(
            sx.is_finite() && sx > 0.0 && sy.is_finite() && sy > 0.0 && sr == sx.min(sy),
            "ZEUS_FUZZ_SEED={seed} frame_scale=({sx},{sy},{sr})"
        );
    }
}
