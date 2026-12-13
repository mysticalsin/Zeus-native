//! Pure window layout geometry, screen-edge drag-to-snap zones, cross-display
//! frame rebasing, and per-window frame restore history.

#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(C)]
pub struct Rect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Rect {
    pub const ZERO: Self = Self { x: 0.0, y: 0.0, width: 0.0, height: 0.0 };

    pub fn is_valid(self) -> bool {
        self.x.is_finite()
            && self.y.is_finite()
            && self.width.is_finite()
            && self.height.is_finite()
            && self.width > 0.0
            && self.height > 0.0
    }
}

/// Complete snap layout zones matching keyboard shortcuts, menu snap, and edge drag-to-snap.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum SnapZone {
    None = 0,
    LeftHalf = 1,
    RightHalf = 2,
    TopHalf = 3,
    BottomHalf = 4,
    Center = 5,
    TopLeft = 6,
    TopRight = 7,
    BottomLeft = 8,
    BottomRight = 9,
    LeftThird = 10,
    CenterThird = 11,
    RightThird = 12,
    LeftTwoThirds = 13,
    RightTwoThirds = 14,
    Fill = 15,
}

impl SnapZone {
    pub fn from_i32(v: i32) -> Self {
        match v {
            1 => Self::LeftHalf,
            2 => Self::RightHalf,
            3 => Self::TopHalf,
            4 => Self::BottomHalf,
            5 => Self::Center,
            6 => Self::TopLeft,
            7 => Self::TopRight,
            8 => Self::BottomLeft,
            9 => Self::BottomRight,
            10 => Self::LeftThird,
            11 => Self::CenterThird,
            12 => Self::RightThird,
            13 => Self::LeftTwoThirds,
            14 => Self::RightTwoThirds,
            15 => Self::Fill,
            _ => Self::None,
        }
    }
}

/// Computes the target window frame (in AX top-left coordinates) for `zone` inside `visible`.
pub fn snap_frame(zone: SnapZone, visible: Rect, gap: f64) -> Rect {
    if !visible.is_valid() {
        return Rect::ZERO;
    }
    let vis_right = visible.x + visible.width;
    let vis_bottom = visible.y + visible.height;
    if !vis_right.is_finite() || !vis_bottom.is_finite() {
        return Rect::ZERO;
    }
    let max_gap_w = ((visible.width - 3.0) / 4.0).max(0.0);
    let max_gap_h = ((visible.height - 2.0) / 3.0).max(0.0);
    let raw_g = if gap.is_finite() { gap.clamp(0.0, 48.0) } else { 0.0 };
    let g = raw_g.min(max_gap_w).min(max_gap_h);

    let vx = visible.x + g;
    let vy = visible.y + g;
    let vw = (visible.width - 2.0 * g).max(1.0).min(visible.width);
    let vh = (visible.height - 2.0 * g).max(1.0).min(visible.height);
    let half_w = ((vw - g) / 2.0).max(1.0);
    let half_h = ((vh - g) / 2.0).max(1.0);
    let third_w = ((vw - 2.0 * g) / 3.0).max(1.0);
    let two_thirds_w = (third_w * 2.0 + g).min(vw);

    let r = |x: f64, y: f64, w: f64, h: f64| -> Rect {
        let clamped_x = x.round().clamp(visible.x, vis_right);
        let clamped_y = y.round().clamp(visible.y, vis_bottom);
        let avail_w = (vis_right - clamped_x).max(0.0);
        let avail_h = (vis_bottom - clamped_y).max(0.0);
        let max_w = if avail_w >= 1.0 { avail_w } else { visible.width };
        let max_h = if avail_h >= 1.0 { avail_h } else { visible.height };
        let final_x = if avail_w >= 1.0 { clamped_x } else { visible.x };
        let final_y = if avail_h >= 1.0 { clamped_y } else { visible.y };
        let final_w = if max_w >= 1.0 {
            w.round().clamp(1.0, max_w)
        } else {
            visible.width
        };
        let final_h = if max_h >= 1.0 {
            h.round().clamp(1.0, max_h)
        } else {
            visible.height
        };
        let rect = Rect {
            x: final_x,
            y: final_y,
            width: final_w,
            height: final_h,
        };
        if rect.is_valid() && (rect.x + rect.width).is_finite() && (rect.y + rect.height).is_finite() {
            rect
        } else {
            Rect::ZERO
        }
    };

    match zone {
        SnapZone::None => Rect::ZERO,
        SnapZone::Fill => r(vx, vy, vw, vh),
        SnapZone::LeftHalf => r(vx, vy, half_w, vh),
        SnapZone::RightHalf => r(vx + half_w + g, vy, (vw - half_w - g).max(1.0), vh),
        SnapZone::TopHalf => r(vx, vy, vw, half_h),
        SnapZone::BottomHalf => r(vx, vy + half_h + g, vw, (vh - half_h - g).max(1.0)),
        SnapZone::Center => {
            let cw = (vw * 0.72).max(320.0).min(vw);
            let ch = (vh * 0.80).max(240.0).min(vh);
            r(vx + (vw - cw) / 2.0, vy + (vh - ch) / 2.0, cw, ch)
        }
        SnapZone::TopLeft => r(vx, vy, half_w, half_h),
        SnapZone::TopRight => r(vx + half_w + g, vy, (vw - half_w - g).max(1.0), half_h),
        SnapZone::BottomLeft => r(vx, vy + half_h + g, half_w, (vh - half_h - g).max(1.0)),
        SnapZone::BottomRight => r(
            vx + half_w + g,
            vy + half_h + g,
            (vw - half_w - g).max(1.0),
            (vh - half_h - g).max(1.0),
        ),
        SnapZone::LeftThird => r(vx, vy, third_w, vh),
        SnapZone::CenterThird => r(vx + third_w + g, vy, third_w, vh),
        SnapZone::RightThird => r(vx + (third_w + g) * 2.0, vy, (vw - (third_w + g) * 2.0).max(1.0), vh),
        SnapZone::LeftTwoThirds => r(vx, vy, two_thirds_w, vh),
        SnapZone::RightTwoThirds => r(vx + third_w + g, vy, (vw - third_w - g).max(1.0), vh),
    }
}

/// Detects which screen-edge snap zone the dragged pointer `(px, py)` (in AX top-left coordinates)
/// is hovering inside `visible`. Corners trigger quarter snaps; left/right edges trigger halves;
/// top edge triggers Fill.
pub fn edge_snap_zone(px: f64, py: f64, visible: Rect, edge_margin: f64, corner_size: f64) -> SnapZone {
    if !visible.is_valid() || !px.is_finite() || !py.is_finite() {
        return SnapZone::None;
    }
    let margin = if edge_margin.is_finite() { edge_margin.clamp(6.0, 48.0) } else { 16.0 };
    let corner = if corner_size.is_finite() { corner_size.clamp(32.0, 200.0) } else { 90.0 };

    let right = visible.x + visible.width;
    let bottom = visible.y + visible.height;
    if !right.is_finite() || !bottom.is_finite() {
        return SnapZone::None;
    }
    if px < visible.x - margin || px > right + margin || py < visible.y - margin || py > bottom + margin {
        return SnapZone::None;
    }

    let near_left = px <= visible.x + margin;
    let near_right = px >= right - margin;
    let near_top = py <= visible.y + margin;
    let near_bottom = py >= bottom - margin;

    if (near_left && py <= visible.y + corner) || (near_top && px <= visible.x + corner) {
        return SnapZone::TopLeft;
    }
    if (near_right && py <= visible.y + corner) || (near_top && px >= right - corner) {
        return SnapZone::TopRight;
    }
    if (near_left && py >= bottom - corner) || (near_bottom && px <= visible.x + corner) {
        return SnapZone::BottomLeft;
    }
    if (near_right && py >= bottom - corner) || (near_bottom && px >= right - corner) {
        return SnapZone::BottomRight;
    }
    if near_left {
        return SnapZone::LeftHalf;
    }
    if near_right {
        return SnapZone::RightHalf;
    }
    if near_top {
        return SnapZone::Fill;
    }
    if near_bottom {
        return SnapZone::BottomHalf;
    }
    SnapZone::None
}

/// Rebases a window frame proportionally from `from_display` to `to_display`, clamping its
/// dimensions and origin inside `to_display` even across mixed aspect ratios or negative origins.
pub fn move_frame_between_displays(window: Rect, from_display: Rect, to_display: Rect) -> Rect {
    if !to_display.is_valid()
        || !(to_display.x + to_display.width).is_finite()
        || !(to_display.y + to_display.height).is_finite()
    {
        return Rect::ZERO;
    }
    if !window.is_valid() || !from_display.is_valid() {
        return to_display;
    }
    let rel_w = (window.width / from_display.width).clamp(0.1, 1.0);
    let rel_h = (window.height / from_display.height).clamp(0.1, 1.0);
    let new_w = (rel_w * to_display.width).min(to_display.width).max(120.0_f64.min(to_display.width));
    let new_h = (rel_h * to_display.height).min(to_display.height).max(90.0_f64.min(to_display.height));

    let from_span_x = (from_display.width - window.width).max(1.0);
    let from_span_y = (from_display.height - window.height).max(1.0);
    let raw_frac_x = (window.x - from_display.x) / from_span_x;
    let raw_frac_y = (window.y - from_display.y) / from_span_y;
    let frac_x = if raw_frac_x.is_finite() { raw_frac_x.clamp(0.0, 1.0) } else { 0.0 };
    let frac_y = if raw_frac_y.is_finite() { raw_frac_y.clamp(0.0, 1.0) } else { 0.0 };

    let to_span_x = (to_display.width - new_w).max(0.0);
    let to_span_y = (to_display.height - new_h).max(0.0);

    let out_w = if to_display.width >= 1.0 {
        new_w.round().clamp(1.0, to_display.width)
    } else {
        to_display.width
    };
    let out_h = if to_display.height >= 1.0 {
        new_h.round().clamp(1.0, to_display.height)
    } else {
        to_display.height
    };
    let max_x = to_display.x + (to_display.width - out_w).max(0.0);
    let max_y = to_display.y + (to_display.height - out_h).max(0.0);
    let raw_x = to_display.x + frac_x * to_span_x;
    let raw_y = to_display.y + frac_y * to_span_y;
    let out_x = if raw_x.is_finite() { raw_x.round().clamp(to_display.x, max_x) } else { to_display.x };
    let out_y = if raw_y.is_finite() { raw_y.round().clamp(to_display.y, max_y) } else { to_display.y };

    let out = Rect {
        x: out_x,
        y: out_y,
        width: out_w,
        height: out_h,
    };
    if out.is_valid() { out } else { to_display }
}

/// Computes the next window index when cycling through an active app's windows on Dock click.
pub fn dock_cycle_next_index(count: usize, current: usize) -> usize {
    if count <= 1 {
        return 0;
    }
    ((current % count) + 1) % count
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snap_frames_stay_within_visible_display_bounds() {
        let vis = Rect { x: -1440.0, y: 25.0, width: 1440.0, height: 875.0 };
        for code in 1..=15 {
            let zone = SnapZone::from_i32(code);
            let frame = snap_frame(zone, vis, 8.0);
            assert!(frame.is_valid(), "zone {zone:?}");
            assert!(frame.x >= vis.x && frame.y >= vis.y, "zone {zone:?}");
            assert!(frame.x + frame.width <= vis.x + vis.width + 1.0, "zone {zone:?}");
            assert!(frame.y + frame.height <= vis.y + vis.height + 1.0, "zone {zone:?}");
        }
    }

    #[test]
    fn edge_snap_detects_corners_edges_and_interior() {
        let vis = Rect { x: 0.0, y: 25.0, width: 1440.0, height: 875.0 };
        assert_eq!(edge_snap_zone(5.0, 400.0, vis, 16.0, 90.0), SnapZone::LeftHalf);
        assert_eq!(edge_snap_zone(1435.0, 400.0, vis, 16.0, 90.0), SnapZone::RightHalf);
        assert_eq!(edge_snap_zone(720.0, 30.0, vis, 16.0, 90.0), SnapZone::Fill);
        assert_eq!(edge_snap_zone(5.0, 30.0, vis, 16.0, 90.0), SnapZone::TopLeft);
        assert_eq!(edge_snap_zone(1435.0, 30.0, vis, 16.0, 90.0), SnapZone::TopRight);
        assert_eq!(edge_snap_zone(5.0, 895.0, vis, 16.0, 90.0), SnapZone::BottomLeft);
        assert_eq!(edge_snap_zone(1435.0, 895.0, vis, 16.0, 90.0), SnapZone::BottomRight);
        assert_eq!(edge_snap_zone(720.0, 450.0, vis, 16.0, 90.0), SnapZone::None);
    }

    #[test]
    fn move_between_displays_preserves_proportions_on_negative_origins() {
        let main = Rect { x: 0.0, y: 25.0, width: 1512.0, height: 957.0 };
        let left = Rect { x: -2560.0, y: 0.0, width: 2560.0, height: 1440.0 };
        let win = Rect { x: 0.0, y: 25.0, width: 756.0, height: 957.0 };
        let moved = move_frame_between_displays(win, main, left);
        assert_eq!(moved.x, -2560.0);
        assert_eq!(moved.y, 0.0);
        assert!((moved.width - 1280.0).abs() <= 1.0);
        assert!((moved.height - 1440.0).abs() <= 1.0);
    }
}
