use crate::Point;

/// Damped follow. Response 0.2 s, damping 0.6. The rest spot is 35 pt right and 25 pt down
/// from the pointer when down is a smaller y.
pub struct Spring {
    pub position: Point,
    pub velocity: Point,
}

impl Spring {
    pub const RESPONSE: f64 = 0.2;
    pub const DAMPING: f64 = 0.6;
    pub const OFFSET_X: f64 = 35.0;
    pub const OFFSET_Y: f64 = 25.0;

    pub fn rest(pointer: Point) -> Point {
        let p = sanitize_point(pointer);
        Point::new(
            sanitize_finite(p.x + Self::OFFSET_X, p.x),
            sanitize_finite(p.y - Self::OFFSET_Y, p.y),
        )
    }

    pub fn tracks_pointer(show_is_never: bool) -> bool {
        !show_is_never
    }

    pub fn stepped(&self, target: Point, dt: f64, reduced_motion: bool) -> Self {
        let safe_target = sanitize_point(target);
        if reduced_motion {
            return Self { position: safe_target, velocity: Point::ZERO };
        }
        let safe_pos = sanitize_point(self.position);
        let safe_vel = sanitize_point(self.velocity);
        if !dt.is_finite() || dt <= 0.0 {
            return Self { position: safe_pos, velocity: safe_vel };
        }
        let clamped_dt = dt.min(10.0);
        let x = axis(safe_pos.x, safe_vel.x, safe_target.x, clamped_dt);
        let y = axis(safe_pos.y, safe_vel.y, safe_target.y, clamped_dt);
        Self { position: Point::new(x.0, y.0), velocity: Point::new(x.1, y.1) }
    }
}

fn sanitize_finite(v: f64, fallback: f64) -> f64 {
    if v.is_finite() { v } else { fallback }
}

fn sanitize_point(p: Point) -> Point {
    Point::new(sanitize_finite(p.x, 0.0), sanitize_finite(p.y, 0.0))
}

fn safe_midpoint(a: f64, b: f64) -> f64 {
    let diff = b - a;
    if diff.is_finite() {
        let mid = a + diff * 0.5;
        if mid.is_finite() {
            return mid;
        }
    }
    sanitize_finite(a * 0.5 + b * 0.5, a)
}

fn safe_lerp(a: f64, b: f64, t: f64) -> f64 {
    let diff = b - a;
    if diff.is_finite() {
        let val = a + diff * t;
        if val.is_finite() {
            return val;
        }
    }
    sanitize_finite((1.0 - t) * a + t * b, if t < 0.5 { a } else { b })
}

fn axis(pos: f64, vel: f64, target: f64, dt: f64) -> (f64, f64) {
    let omega = 2.0 * std::f64::consts::PI / Spring::RESPONSE;
    let zeta = Spring::DAMPING;
    let x0 = pos - target;
    if !x0.is_finite() {
        return (target, 0.0);
    }
    let beta = zeta * omega;
    let omega_d = omega * (1.0 - zeta * zeta).max(0.0).sqrt();
    let decay = (-beta * dt).exp();
    let sine = (omega_d * dt).sin();
    let cosine = (omega_d * dt).cos();
    let swing = (vel + beta * x0) / omega_d;
    let offset = decay * (x0 * cosine + swing * sine);
    let speed = -beta * offset + decay * omega_d * (-x0 * sine + swing * cosine);
    let next_pos = target + offset;
    if !offset.is_finite() || !speed.is_finite() || !next_pos.is_finite() {
        return (target, 0.0);
    }
    (next_pos, speed)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Flight {
    pub from: Point,
    pub control: Point,
    pub to: Point,
    pub duration: f64,
    pub reduced_motion: bool,
}

impl Flight {
    pub const SCALE_REST: f64 = 1.0;
    pub const SCALE_PEAK: f64 = 1.3;
    pub const GLOW_REST: f64 = 8.0;
    pub const GLOW_PEAK: f64 = 14.0;

    pub fn duration(distance: f64, reduced_motion: bool) -> f64 {
        if reduced_motion {
            return 0.0;
        }
        if !distance.is_finite() || distance <= 0.0 {
            return 0.6;
        }
        let clamped = (distance / 800.0).clamp(0.6, 1.4);
        (clamped * 1000.0).round() / 1000.0
    }

    pub fn plan(from: Point, to: Point, reduced_motion: bool) -> Self {
        Self::plan_with_tangent(from, to, None, reduced_motion)
    }

    /// `departure` is the direction the companion is already facing. It becomes the control
    /// arm so a return home does not snap the rotation.
    pub fn plan_with_tangent(from: Point, to: Point, departure: Option<Point>, reduced_motion: bool) -> Self {
        let from = sanitize_point(from);
        let to = sanitize_point(to);
        let dx = to.x - from.x;
        let dy = to.y - from.y;
        let distance = if dx.is_finite() && dy.is_finite() {
            dx.hypot(dy)
        } else {
            f64::INFINITY
        };
        let lift = if distance.is_finite() { (0.2 * distance).min(80.0) } else { 80.0 };
        let raw_control = match unit(departure) {
            Some(tangent) if lift > 0.0 => Point::new(
                sanitize_finite(from.x + tangent.x * lift, from.x),
                sanitize_finite(from.y + tangent.y * lift, from.y),
            ),
            _ => {
                let mid_x = safe_midpoint(from.x, to.x);
                let mid_y = safe_midpoint(from.y, to.y);
                Point::new(mid_x, sanitize_finite(mid_y + lift, mid_y))
            }
        };
        let duration = if distance.is_finite() {
            Self::duration(distance, reduced_motion)
        } else if reduced_motion {
            0.0
        } else {
            1.4
        };
        Self {
            from,
            control: sanitize_point(raw_control),
            to,
            duration,
            reduced_motion,
        }
    }

    pub fn sample(&self, time: f64) -> FlightSample {
        let linear = linear(time, self.duration);
        let eased = (linear * linear * (3.0 - 2.0 * linear)).clamp(0.0, 1.0);
        let position = self.bezier(eased);
        let tangent = self.bezier_tangent(eased);
        let mag = tangent.x.hypot(tangent.y);
        let rotation = if mag.is_finite() && mag > 0.0001 {
            let deg = tangent.x.atan2(tangent.y) * 180.0 / std::f64::consts::PI;
            sanitize_finite(deg, 0.0)
        } else {
            0.0
        };
        let pulse = if self.reduced_motion {
            0.0
        } else {
            (std::f64::consts::PI * linear).sin().clamp(0.0, 1.0)
        };
        FlightSample {
            position,
            rotation,
            scale: (Self::SCALE_REST + (Self::SCALE_PEAK - Self::SCALE_REST) * pulse)
                .clamp(Self::SCALE_REST, Self::SCALE_PEAK),
            glow: (Self::GLOW_REST + (Self::GLOW_PEAK - Self::GLOW_REST) * pulse)
                .clamp(Self::GLOW_REST, Self::GLOW_PEAK),
            progress: linear,
        }
    }

    fn bezier(&self, t: f64) -> Point {
        let from = sanitize_point(self.from);
        let control = sanitize_point(self.control);
        let to = sanitize_point(self.to);
        let ax = safe_lerp(from.x, control.x, t);
        let ay = safe_lerp(from.y, control.y, t);
        let bx = safe_lerp(control.x, to.x, t);
        let by = safe_lerp(control.y, to.y, t);
        Point::new(safe_lerp(ax, bx, t), safe_lerp(ay, by, t))
    }

    fn bezier_tangent(&self, t: f64) -> Point {
        let from = sanitize_point(self.from);
        let control = sanitize_point(self.control);
        let to = sanitize_point(self.to);
        // Scale-safe derivative: 2 * lerp(control - from, to - control, t).
        let d1x = control.x - from.x;
        let d1y = control.y - from.y;
        let d2x = to.x - control.x;
        let d2y = to.y - control.y;
        if d1x.is_finite() && d1y.is_finite() && d2x.is_finite() && d2y.is_finite() {
            let tx = safe_lerp(d1x, d2x, t);
            let ty = safe_lerp(d1y, d2y, t);
            let scaled_x = 2.0 * tx;
            let scaled_y = 2.0 * ty;
            if scaled_x.is_finite() && scaled_y.is_finite() {
                return Point::new(scaled_x, scaled_y);
            }
            return Point::new(tx, ty);
        }
        // Extreme coordinate fallback using halved deltas to preserve direction.
        let s1x = control.x * 0.5 - from.x * 0.5;
        let s1y = control.y * 0.5 - from.y * 0.5;
        let s2x = to.x * 0.5 - control.x * 0.5;
        let s2y = to.y * 0.5 - control.y * 0.5;
        Point::new(safe_lerp(s1x, s2x, t), safe_lerp(s1y, s2y, t))
    }
}

pub struct FlightSample {
    pub position: Point,
    pub rotation: f64,
    pub scale: f64,
    pub glow: f64,
    pub progress: f64,
}

fn unit(vector: Option<Point>) -> Option<Point> {
    let vector = vector?;
    if !vector.x.is_finite() || !vector.y.is_finite() {
        return None;
    }
    let length = vector.x.hypot(vector.y);
    if !length.is_finite() {
        // Rescale extreme finite vectors so unit direction is still recoverable.
        let sx = vector.x * 1e-154;
        let sy = vector.y * 1e-154;
        let slen = sx.hypot(sy);
        if slen.is_finite() && slen > 0.0 {
            return Some(Point::new(sx / slen, sy / slen));
        }
        return None;
    }
    if length <= 0.001 {
        None
    } else {
        Some(Point::new(vector.x / length, vector.y / length))
    }
}

fn linear(time: f64, duration: f64) -> f64 {
    if !duration.is_finite() || duration <= 0.0 {
        1.0
    } else if !time.is_finite() {
        0.0
    } else {
        (time / duration).clamp(0.0, 1.0)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rest_sits_thirty_five_right_and_twenty_five_down() {
        assert_eq!(Spring::rest(Point::new(10.0, 40.0)), Point::new(45.0, 15.0));
    }

    #[test]
    fn reduced_motion_lands_on_the_target_with_no_flight_time() {
        let spring = Spring { position: Point::ZERO, velocity: Point::new(40.0, 0.0) };
        let stepped = spring.stepped(Point::new(80.0, 10.0), 0.016, true);
        assert_eq!(stepped.position, Point::new(80.0, 10.0));
        assert_eq!(stepped.velocity, Point::ZERO);
        let flight = Flight::plan(Point::ZERO, Point::new(600.0, 0.0), true);
        assert_eq!(flight.duration, 0.0);
        let sample = flight.sample(0.0);
        assert_eq!(sample.position, Point::new(600.0, 0.0));
        assert_eq!(sample.scale, Flight::SCALE_REST);
    }

    #[test]
    fn a_six_hundred_point_hop_lifts_eighty_and_lasts_three_quarters_of_a_second() {
        let flight = Flight::plan(Point::ZERO, Point::new(600.0, 0.0), false);
        assert!((flight.duration - 0.75).abs() < 1e-12);
        assert!((flight.control.y - 80.0).abs() < 1e-12);
        assert!((flight.control.x - 300.0).abs() < 1e-12);
        let turned = Flight::plan_with_tangent(Point::ZERO, Point::new(100.0, 0.0), Some(Point::new(0.0, 4.0)), false);
        assert!((turned.control.x).abs() < 1e-12);
        assert!((turned.control.y - 20.0).abs() < 1e-12);
    }

    #[test]
    fn never_does_not_track_the_pointer() {
        assert!(!Spring::tracks_pointer(true));
        assert!(Spring::tracks_pointer(false));
    }
}
