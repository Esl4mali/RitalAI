//! The floating icon's geometry, as on Android. Pure numbers in physical pixels.

/// Logical size of the icon window (`BUBBLE_DP`).
pub const SIZE: f64 = 48.0;
/// A press held this long without moving opens the main window.
pub const LONG_PRESS_MS: u64 = 400;
/// Movement that turns a press into a drag, logical pixels.
pub const DRAG_SLOP: f64 = 6.0;
/// Within this reach of a side edge a drop only docks.
pub const DOCK_ZONE: f64 = 52.0;
/// The icon stays this far from the top and bottom while dragged.
pub const DRAG_MARGIN_Y: f64 = 36.0;
/// Time between two hit tests of the text under the pointer.
pub const HOVER_INTERVAL_MS: u64 = 80;
/// Pointer travel that asks for a new hit test.
pub const HOVER_STEP: f64 = 8.0;
/// A drop this close to the last hit test reuses its text.
pub const DROP_REUSE: f64 = 18.0;
/// The way back to the edge.
pub const SNAP_MS: u64 = 220;
/// Centre of the X above the bottom of the work area, and the reach that counts as on it.
pub const DISMISS_RISE: f64 = 42.0;
pub const DISMISS_REACH: f64 = 50.0;

/// (x, y, width, height)
pub type Area = (i32, i32, i32, i32);

pub fn in_dock_zone(cursor_x: i32, work: Area, scale: f64) -> bool {
    let reach = DOCK_ZONE * scale;
    f64::from(cursor_x - work.0) <= reach || f64::from(work.0 + work.2 - cursor_x) <= reach
}

pub fn over_dismiss(cursor: (i32, i32), work: Area, scale: f64) -> bool {
    let cx = f64::from(work.0) + f64::from(work.2) / 2.0;
    let cy = f64::from(work.1 + work.3) - DISMISS_RISE * scale;
    (f64::from(cursor.0) - cx).hypot(f64::from(cursor.1) - cy) < DISMISS_REACH * scale
}

/// The window follows the pointer from where it was picked up and never leaves the screen.
pub fn drag_position(origin: (i32, i32), delta: (i32, i32), size: (i32, i32), work: Area, scale: f64) -> (i32, i32) {
    let margin = (DRAG_MARGIN_Y * scale).round() as i32;
    let min_y = work.1 + margin;
    (
        (origin.0 + delta.0).clamp(work.0, (work.0 + work.2 - size.0).max(work.0)),
        (origin.1 + delta.1).clamp(min_y, (work.1 + work.3 - size.1 - margin).max(min_y)),
    )
}

/// The edge and the height ratio (of the free height) the icon docks at.
pub fn dock(cursor_x: i32, window_y: i32, window_h: i32, work: Area) -> (&'static str, f64) {
    let edge = if cursor_x >= work.0 + work.2 / 2 { "right" } else { "left" };
    let ratio = f64::from(window_y - work.1) / f64::from((work.3 - window_h).max(1));
    (edge, ratio.clamp(0.12, 0.88))
}

/// Android's `DecelerateInterpolator(1.6)`.
pub fn decelerate(t: f64) -> f64 {
    1.0 - (1.0 - t.clamp(0.0, 1.0)).powf(3.2)
}

/// The box around UI Automation's text rectangles (left, top, width, height, repeated).
pub fn union_rects(values: &[f64]) -> Option<Area> {
    let mut bounds: Option<(f64, f64, f64, f64)> = None;
    for r in values.chunks_exact(4) {
        if !r.iter().all(|v| v.is_finite()) || r[2] <= 0.0 || r[3] <= 0.0 {
            continue;
        }
        let (l, t, right, bottom) = (r[0], r[1], r[0] + r[2], r[1] + r[3]);
        bounds = Some(bounds.map_or((l, t, right, bottom), |b| {
            (b.0.min(l), b.1.min(t), b.2.max(right), b.3.max(bottom))
        }));
    }
    bounds.map(|(l, t, r, b)| (l.round() as i32, t.round() as i32, (r - l).round() as i32, (b - t).round() as i32))
}

#[cfg(test)]
mod tests {
    use super::*;

    const WORK: Area = (1920, 0, 1920, 1040);

    #[test]
    fn only_the_side_edges_dock() {
        assert!(in_dock_zone(1920 + 52, WORK, 1.0));
        assert!(in_dock_zone(3840 - 52, WORK, 1.0));
        assert!(!in_dock_zone(1920 + 53, WORK, 1.0));
        assert!(in_dock_zone(1920 + 100, WORK, 2.0));
    }

    #[test]
    fn the_x_sits_at_the_bottom_centre() {
        assert!(over_dismiss((2880, 998), WORK, 1.0));
        assert!(over_dismiss((2929, 998), WORK, 1.0));
        assert!(!over_dismiss((2931, 998), WORK, 1.0));
        assert!(!over_dismiss((2880, 900), WORK, 1.0));
    }

    #[test]
    fn a_drag_stays_on_screen() {
        assert_eq!(drag_position((3792, 300), (500, -900), (48, 48), WORK, 1.0), (3792, 36));
        assert_eq!(drag_position((1920, 300), (-50, 900), (48, 48), WORK, 1.0), (1920, 956));
    }

    #[test]
    fn docks_on_the_nearer_side() {
        assert_eq!(dock(2000, 496, 48, WORK), ("left", 0.5));
        assert_eq!(dock(3000, 0, 48, WORK), ("right", 0.12));
        assert_eq!(dock(3000, 1040, 48, WORK).1, 0.88);
    }

    #[test]
    fn snapping_ends_exactly_at_the_edge() {
        assert_eq!((decelerate(0.0), decelerate(1.0)), (0.0, 1.0));
        assert!(decelerate(0.5) > 0.85);
    }

    #[test]
    fn text_rectangles_become_one_box() {
        assert_eq!(union_rects(&[10.0, 20.0, 100.0, 18.0, 4.0, 40.0, 50.0, 18.0]), Some((4, 20, 106, 38)));
        assert_eq!(union_rects(&[1.0, 2.0, 0.0, 9.0]), None);
        assert_eq!(union_rects(&[]), None);
    }
}
