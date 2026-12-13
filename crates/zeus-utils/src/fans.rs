//! Pure deterministic fan curve DSP and fail-safe thermal state machine.
//!
//! Computes clamped target fan RPM from temperature curves with configurable hysteresis
//! so fans do not hunt rapidly around a setpoint. Always enforces a hard thermal and
//! stale-sensor safety cutoff that releases control back to macOS native automatic control.

pub const MAX_CURVE_POINTS: usize = 8;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum FanControlMode {
    /// Let macOS / AppleSMC manage fan speed automatically.
    Auto = 0,
    /// Hold a user-selected manual RPM clamped to `[min_rpm, max_rpm]`.
    Manual = 1,
    /// Follow a piecewise-linear temperature curve with hysteresis.
    Curve = 2,
}

impl FanControlMode {
    pub fn from_i32(raw: i32) -> Self {
        match raw {
            1 => Self::Manual,
            2 => Self::Curve,
            _ => Self::Auto,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct CurvePoint {
    pub temp_c: f64,
    /// Normalized speed fraction in `0.0..=1.0` mapped onto `[min_rpm, max_rpm]`.
    pub fraction: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FanEvalResult {
    /// Target RPM to request when `release_to_auto == false`.
    pub target_rpm: f64,
    /// Normalized speed fraction `0.0..=1.0`.
    pub fraction: f64,
    /// True when Zeus must return control to macOS automatic fan management.
    pub release_to_auto: bool,
    /// True when the hard thermal or stale-sensor safety guard tripped.
    pub safety_tripped: bool,
}

#[derive(Debug, Clone)]
pub struct FanControllerMachine {
    mode: FanControlMode,
    manual_rpm: f64,
    hysteresis_c: f64,
    safety_cutoff_c: f64,
    stale_timeout_s: f64,
    points: [CurvePoint; MAX_CURVE_POINTS],
    point_count: usize,
    last_eval_temp_c: Option<f64>,
    last_fraction: f64,
    safety_latched: bool,
}

impl Default for FanControllerMachine {
    fn default() -> Self {
        let mut machine = Self {
            mode: FanControlMode::Auto,
            manual_rpm: 0.0,
            hysteresis_c: 2.0,
            safety_cutoff_c: 95.0,
            stale_timeout_s: 15.0,
            points: [CurvePoint { temp_c: 40.0, fraction: 0.0 }; MAX_CURVE_POINTS],
            point_count: 0,
            last_eval_temp_c: None,
            last_fraction: 0.0,
            safety_latched: false,
        };
        // Balanced default curve: 45C -> 0%, 65C -> 35%, 80C -> 75%, 90C -> 100%.
        machine.set_curve(&[
            CurvePoint { temp_c: 45.0, fraction: 0.0 },
            CurvePoint { temp_c: 65.0, fraction: 0.35 },
            CurvePoint { temp_c: 80.0, fraction: 0.75 },
            CurvePoint { temp_c: 90.0, fraction: 1.0 },
        ]);
        machine
    }
}

impl FanControllerMachine {
    pub fn reset(&mut self) {
        self.last_eval_temp_c = None;
        self.last_fraction = 0.0;
        self.safety_latched = false;
    }

    pub fn configure(
        &mut self,
        mode: FanControlMode,
        manual_rpm: f64,
        hysteresis_c: f64,
        safety_cutoff_c: f64,
        stale_timeout_s: f64,
    ) {
        if self.mode != mode {
            self.last_eval_temp_c = None;
        }
        self.mode = mode;
        self.manual_rpm = if manual_rpm.is_finite() { manual_rpm.max(0.0) } else { 0.0 };
        self.hysteresis_c = if hysteresis_c.is_finite() {
            hysteresis_c.clamp(0.0, 10.0)
        } else {
            2.0
        };
        self.safety_cutoff_c = if safety_cutoff_c.is_finite() {
            safety_cutoff_c.clamp(80.0, 100.0)
        } else {
            95.0
        };
        self.stale_timeout_s = if stale_timeout_s.is_finite() {
            stale_timeout_s.clamp(3.0, 60.0)
        } else {
            15.0
        };
        if mode == FanControlMode::Auto {
            self.safety_latched = false;
        }
    }

    /// Installs up to 8 finite curve points, filtering non-finite entries, clamping fractions to `0..=1`,
    /// sorting monotonically by temperature, and taking the safer (higher) fraction on duplicate temperatures.
    pub fn set_curve(&mut self, raw_points: &[CurvePoint]) {
        let mut valid: Vec<CurvePoint> = raw_points
            .iter()
            .filter(|p| p.temp_c.is_finite() && p.fraction.is_finite())
            .map(|p| CurvePoint {
                temp_c: p.temp_c.clamp(20.0, 105.0),
                fraction: p.fraction.clamp(0.0, 1.0),
            })
            .collect();
        valid.sort_by(|a, b| a.temp_c.total_cmp(&b.temp_c));

        // Deduplicate identical temperatures keeping the higher (safer) fan fraction.
        let mut deduped: Vec<CurvePoint> = Vec::with_capacity(valid.len());
        for p in valid {
            if let Some(last) = deduped.last_mut() {
                if (last.temp_c - p.temp_c).abs() <= 1e-6 {
                    last.fraction = last.fraction.max(p.fraction);
                    continue;
                }
            }
            deduped.push(p);
        }

        // If > MAX_CURVE_POINTS, keep the highest-temperature tail plus lowest endpoint for safety.
        let mut clean = [CurvePoint { temp_c: 0.0, fraction: 0.0 }; MAX_CURVE_POINTS];
        let n = if deduped.len() <= MAX_CURVE_POINTS {
            for (i, p) in deduped.iter().enumerate() {
                clean[i] = *p;
            }
            deduped.len()
        } else {
            clean[0] = deduped[0];
            let tail_start = deduped.len() - (MAX_CURVE_POINTS - 1);
            for (i, p) in deduped[tail_start..].iter().enumerate() {
                clean[i + 1] = *p;
            }
            MAX_CURVE_POINTS
        };

        let changed = self.point_count != n
            || (0..n).any(|i| {
                self.points[i].temp_c != clean[i].temp_c
                    || self.points[i].fraction != clean[i].fraction
            });
        self.points = clean;
        self.point_count = n;
        if changed {
            self.last_eval_temp_c = None;
        }
    }

    pub fn eval(
        &mut self,
        temp_c: f64,
        sensor_age_s: f64,
        min_rpm: f64,
        max_rpm: f64,
    ) -> FanEvalResult {
        let a = if min_rpm.is_finite() { min_rpm.clamp(0.0, 20_000.0) } else { 0.0 };
        let b = if max_rpm.is_finite() { max_rpm.clamp(0.0, 20_000.0) } else { a };
        let (safe_min, safe_max) = if a <= b { (a, b) } else { (b, a) };

        if self.mode == FanControlMode::Auto {
            self.safety_latched = false;
            self.last_eval_temp_c = None;
            return FanEvalResult {
                target_rpm: 0.0,
                fraction: 0.0,
                release_to_auto: true,
                safety_tripped: false,
            };
        }

        // Fail-safe thermal & stale-sensor guard: reject non-finite, impossible <=0 C sentinel,
        // or stale readings by releasing to macOS automatic control immediately.
        let sensor_invalid = !temp_c.is_finite()
            || temp_c <= 0.0
            || !sensor_age_s.is_finite()
            || sensor_age_s < 0.0
            || sensor_age_s > self.stale_timeout_s;
        if sensor_invalid || temp_c >= self.safety_cutoff_c {
            self.safety_latched = true;
            self.last_eval_temp_c = None;
            return FanEvalResult {
                target_rpm: safe_max,
                fraction: 1.0,
                release_to_auto: true,
                safety_tripped: true,
            };
        }

        // Require cooling 5 C below safety cutoff before leaving safety latch.
        if self.safety_latched {
            if temp_c <= self.safety_cutoff_c - 5.0 {
                self.safety_latched = false;
            } else {
                return FanEvalResult {
                    target_rpm: safe_max,
                    fraction: 1.0,
                    release_to_auto: true,
                    safety_tripped: true,
                };
            }
        }

        match self.mode {
            FanControlMode::Auto => FanEvalResult {
                target_rpm: 0.0,
                fraction: 0.0,
                release_to_auto: true,
                safety_tripped: false,
            },
            FanControlMode::Manual => {
                let target = self.manual_rpm.clamp(safe_min, safe_max);
                let span = safe_max - safe_min;
                let frac = if span > 1e-6 {
                    ((target - safe_min) / span).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                self.last_fraction = frac;
                FanEvalResult {
                    target_rpm: target.round().clamp(safe_min, safe_max),
                    fraction: frac,
                    release_to_auto: false,
                    safety_tripped: false,
                }
            }
            FanControlMode::Curve => {
                if self.point_count == 0 {
                    // Fail safe on empty/all-NaN curve: hand back to macOS Auto instead of pinning 0% RPM.
                    return FanEvalResult {
                        target_rpm: safe_max,
                        fraction: 1.0,
                        release_to_auto: true,
                        safety_tripped: false,
                    };
                }
                // Apply deadband hysteresis when cooling down; rising heat always responds promptly.
                let effective_temp = match self.last_eval_temp_c {
                    Some(prev) if temp_c < prev && (prev - temp_c) < self.hysteresis_c => prev,
                    _ => {
                        self.last_eval_temp_c = Some(temp_c);
                        temp_c
                    }
                };
                let frac = self.sample_curve(effective_temp);
                self.last_fraction = frac;
                let target = (safe_min + frac * (safe_max - safe_min)).clamp(safe_min, safe_max);
                FanEvalResult {
                    target_rpm: target.round().clamp(safe_min, safe_max),
                    fraction: frac,
                    release_to_auto: false,
                    safety_tripped: false,
                }
            }
        }
    }

    fn sample_curve(&self, temp_c: f64) -> f64 {
        if self.point_count == 0 {
            return 1.0;
        }
        let first = self.points[0];
        if temp_c <= first.temp_c || self.point_count == 1 {
            return first.fraction;
        }
        let last = self.points[self.point_count - 1];
        if temp_c >= last.temp_c {
            return last.fraction;
        }
        for i in 0..(self.point_count - 1) {
            let a = self.points[i];
            let b = self.points[i + 1];
            if temp_c >= a.temp_c && temp_c <= b.temp_c {
                let dx = b.temp_c - a.temp_c;
                if dx <= 1e-6 {
                    return a.fraction.max(b.fraction);
                }
                let t = ((temp_c - a.temp_c) / dx).clamp(0.0, 1.0);
                return (a.fraction + t * (b.fraction - a.fraction)).clamp(0.0, 1.0);
            }
        }
        last.fraction
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn curve_interpolates_monotonically_and_applies_cooling_hysteresis() {
        let mut fc = FanControllerMachine::default();
        fc.configure(FanControlMode::Curve, 0.0, 3.0, 95.0, 15.0);
        fc.set_curve(&[
            CurvePoint { temp_c: 80.0, fraction: 0.8 },
            CurvePoint { temp_c: 40.0, fraction: 0.0 },
            CurvePoint { temp_c: 60.0, fraction: 0.4 },
        ]);

        let at50 = fc.eval(50.0, 0.5, 1200.0, 6200.0);
        assert!(!at50.release_to_auto);
        assert!((at50.fraction - 0.2).abs() < 1e-6);
        assert_eq!(at50.target_rpm, 2200.0);

        // Rising temperature responds immediately.
        let at70 = fc.eval(70.0, 0.5, 1200.0, 6200.0);
        assert!((at70.fraction - 0.6).abs() < 1e-6);
        assert_eq!(at70.target_rpm, 4200.0);

        // Minor 2 C dip inside 3 C hysteresis holds previous speed (anti-hunting),
        // even if set_curve is re-invoked with identical curve points (in any order).
        fc.set_curve(&[
            CurvePoint { temp_c: 40.0, fraction: 0.0 },
            CurvePoint { temp_c: 80.0, fraction: 0.8 },
            CurvePoint { temp_c: 60.0, fraction: 0.4 },
        ]);
        let dip = fc.eval(68.0, 0.5, 1200.0, 6200.0);
        assert_eq!(dip.target_rpm, 4200.0);

        // Cooling past 3 C hysteresis steps down smoothly.
        let cooled = fc.eval(66.5, 0.5, 1200.0, 6200.0);
        assert!(cooled.target_rpm < 4200.0);
    }

    #[test]
    fn thermal_and_stale_sensor_safety_always_release_to_auto() {
        let mut fc = FanControllerMachine::default();
        fc.configure(FanControlMode::Manual, 2500.0, 2.0, 95.0, 10.0);

        let ok = fc.eval(60.0, 1.0, 1200.0, 6000.0);
        assert!(!ok.release_to_auto);
        assert_eq!(ok.target_rpm, 2500.0);

        // Overheat immediately trips safety and releases to macOS Auto.
        let hot = fc.eval(95.5, 1.0, 1200.0, 6000.0);
        assert!(hot.release_to_auto);
        assert!(hot.safety_tripped);

        // Remains latched until cooled 5 C below cutoff (90 C).
        let still_warm = fc.eval(92.0, 1.0, 1200.0, 6000.0);
        assert!(still_warm.release_to_auto);
        assert!(still_warm.safety_tripped);

        let recovered = fc.eval(89.5, 1.0, 1200.0, 6000.0);
        assert!(!recovered.release_to_auto);
        assert!(!recovered.safety_tripped);

        // Stale or NaN sensor also forces immediate Auto release.
        assert!(fc.eval(55.0, 20.0, 1200.0, 6000.0).release_to_auto);
        assert!(fc.eval(f64::NAN, 0.5, 1200.0, 6000.0).release_to_auto);
    }

    #[test]
    fn property_walk_never_produces_nan_or_out_of_range_rpm() {
        let mut fc = FanControllerMachine::default();
        for mode_raw in 0..=2 {
            fc.configure(FanControlMode::from_i32(mode_raw), 99999.0, 2.0, 95.0, 15.0);
            for temp in [-50.0, 0.0, 45.0, 72.5, 95.0, 120.0, f64::NAN, f64::INFINITY] {
                let res = fc.eval(temp, 0.5, 1200.0, 5800.0);
                assert!(res.target_rpm.is_finite());
                assert!(res.fraction.is_finite() && (0.0..=1.0).contains(&res.fraction));
                if !res.release_to_auto {
                    assert!((1200.0..=5800.0).contains(&res.target_rpm));
                }
            }
        }
    }
}
