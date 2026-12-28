//! Where the popup sits. Pure geometry in physical pixels, so it can be tested without a window.

/// Logical size limit of the popup window, shadow padding included.
pub const MAX_WIDTH: f64 = 458.0;
/// Logical diameter of the floating bubble orb rendered inside the 56x56 bubble window.
pub const BUBBLE_ORB_SIZE: f64 = 42.0;
/// Gap kept to the edges of the work area, logical pixels.
const MARGIN: f64 = 8.0;
/// Half the height of the single row, padding included: the row is centred on the bubble.
const HALF_ROW: f64 = 36.0;
/// Room a result needs below the row before the popup grows upwards instead.
const GROW_ROOM: f64 = 340.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

/// The edge that stays put while the popup grows or shrinks.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum EdgeX {
    Left(i32),
    Right(i32),
    Center(i32),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum EdgeY {
    Top(i32),
    Bottom(i32),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Anchor {
    pub x: EdgeX,
    pub y: EdgeY,
    pub work: Rect,
    pub scale: f64,
}

fn px(logical: f64, scale: f64) -> i32 {
    (logical * scale).round() as i32
}

/// Grows downwards unless there is little room below and more above.
fn edge_y(top: i32, bottom: i32, work: Rect, scale: f64) -> EdgeY {
    let below = work.y + work.h - top;
    let above = bottom - work.y;
    if below < px(GROW_ROOM, scale) && above > below {
        EdgeY::Bottom(bottom)
    } else {
        EdgeY::Top(top)
    }
}

/// Beside the bubble, flush against its screen edge (the bubble hides while this bar is shown).
pub fn beside_bubble(bubble: Rect, work: Rect, scale: f64) -> Anchor {
    let docked_right = bubble.x + bubble.w / 2 >= work.x + work.w / 2;
    let margin = px(MARGIN, scale);
    let x = if docked_right {
        EdgeX::Right(work.x + work.w - margin)
    } else {
        EdgeX::Left(work.x + margin)
    };
    let centre = bubble.y + bubble.h / 2;
    let half = px(HALF_ROW, scale);
    Anchor {
        x,
        y: edge_y(centre - half, centre + half, work, scale),
        work,
        scale,
    }
}

/// Just under the cursor, opening towards the reading direction and away from the near edge.
pub fn beside_cursor(cx: i32, cy: i32, work: Rect, scale: f64, rtl: bool) -> Anchor {
    let lead = px(24.0, scale);
    let need = px(MAX_WIDTH, scale);
    let fits_right = cx - lead + need <= work.x + work.w;
    let fits_left = cx + lead - need >= work.x;
    let opens_left = if rtl { fits_left } else { !fits_right };
    let x = if opens_left {
        EdgeX::Right(cx + lead)
    } else {
        EdgeX::Left(cx - lead)
    };
    let gap = px(12.0, scale);
    Anchor {
        x,
        y: edge_y(cy + gap, cy - gap, work, scale),
        work,
        scale,
    }
}

/// Under the paragraph the icon was dropped on, or above it when there is no room.
pub fn under_target(target: Rect, work: Rect, scale: f64) -> Anchor {
    let gap = px(MARGIN, scale);
    Anchor {
        x: EdgeX::Center(target.x + target.w / 2),
        y: edge_y(target.y + target.h + gap, target.y - gap, work, scale),
        work,
        scale,
    }
}

/// Largest logical size the popup may take on this screen.
pub fn max_size(anchor: &Anchor) -> (f64, f64) {
    let width = anchor.work.w as f64 / anchor.scale - 2.0 * MARGIN;
    let height = anchor.work.h as f64 / anchor.scale - 2.0 * MARGIN;
    (width.clamp(160.0, MAX_WIDTH), height.max(120.0))
}

/// Window rectangle for a measured logical size, always inside the work area.
pub fn place(anchor: &Anchor, width: f64, height: f64) -> Rect {
    let (max_w, max_h) = max_size(anchor);
    let w = px(width.clamp(1.0, max_w), anchor.scale);
    let h = px(height.clamp(1.0, max_h), anchor.scale);
    let margin = px(MARGIN, anchor.scale);
    let x = match anchor.x {
        EdgeX::Left(edge) => edge,
        EdgeX::Right(edge) => edge - w,
        EdgeX::Center(middle) => middle - w / 2,
    };
    let y = match anchor.y {
        EdgeY::Top(edge) => edge,
        EdgeY::Bottom(edge) => edge - h,
    };
    let work = anchor.work;
    let min_x = work.x + margin;
    let min_y = work.y + margin;
    Rect {
        x: x.clamp(min_x, (work.x + work.w - w - margin).max(min_x)),
        y: y.clamp(min_y, (work.y + work.h - h - margin).max(min_y)),
        w,
        h,
    }
}

/// Computes the bubble orb's top-left offset relative to `radial`'s top-left in logical pixels.
pub fn morph_from_bubble(bubble: Rect, radial: Rect, scale: f64) -> crate::models::MorphFrom {
    let safe_scale = if scale.is_finite() && scale > 0.0 { scale } else { 1.0 };
    let bubble_cx = bubble.x as f64 + bubble.w as f64 / 2.0;
    let bubble_cy = bubble.y as f64 + bubble.h as f64 / 2.0;
    let orb_phys = BUBBLE_ORB_SIZE * safe_scale;
    let orb_left = bubble_cx - orb_phys / 2.0;
    let orb_top = bubble_cy - orb_phys / 2.0;
    crate::models::MorphFrom {
        dx: ((orb_left - radial.x as f64) / safe_scale * 100.0).round() / 100.0,
        dy: ((orb_top - radial.y as f64) / safe_scale * 100.0).round() / 100.0,
        size: BUBBLE_ORB_SIZE,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WORK: Rect = Rect {
        x: 1920,
        y: 0,
        w: 1920,
        h: 1040,
    };

    fn bubble(x: i32, y: i32) -> Rect {
        Rect { x, y, w: 96, h: 96 }
    }

    #[test]
    fn sits_beside_the_bubble_and_keeps_that_edge() {
        let right = beside_bubble(bubble(3744, 300), WORK, 1.0);
        for width in [200.0, 430.0] {
            let r = place(&right, width, 72.0);
            assert_eq!((r.x + r.w, r.y), (3832, 312));
        }
        let left = beside_bubble(bubble(1920, 300), WORK, 1.0);
        assert_eq!(place(&left, 300.0, 72.0).x, 1928);
    }

    #[test]
    fn low_popups_grow_upwards_from_a_fixed_bottom() {
        let low = beside_bubble(bubble(3756, 900), WORK, 1.0);
        let small = place(&low, 300.0, 72.0);
        let tall = place(&low, 300.0, 320.0);
        assert_eq!(small.y + small.h, tall.y + tall.h);
    }

    #[test]
    fn stays_inside_the_work_area_of_its_screen() {
        for (cx, cy) in [(1921, 1), (3839, 1039), (1921, 1039), (3839, 1)] {
            for rtl in [false, true] {
                let r = place(&beside_cursor(cx, cy, WORK, 1.5, rtl), 430.0, 600.0);
                assert!(r.x >= WORK.x && r.x + r.w <= WORK.x + WORK.w, "{r:?}");
                assert!(r.y >= WORK.y && r.y + r.h <= WORK.y + WORK.h, "{r:?}");
            }
        }
    }

    #[test]
    fn opens_towards_the_reading_direction() {
        assert_eq!(
            beside_cursor(2800, 200, WORK, 1.0, false).x,
            EdgeX::Left(2776)
        );
        assert_eq!(
            beside_cursor(2800, 200, WORK, 1.0, true).x,
            EdgeX::Right(2824)
        );
    }

    #[test]
    fn sits_under_the_dropped_paragraph_and_above_a_low_one() {
        let high = place(&under_target(Rect { x: 2400, y: 100, w: 600, h: 80 }, WORK, 1.0), 300.0, 200.0);
        assert_eq!((high.x, high.y), (2550, 188));
        let low = place(&under_target(Rect { x: 2400, y: 900, w: 600, h: 80 }, WORK, 1.0), 300.0, 200.0);
        assert_eq!(low.y + low.h, 892);
    }

    #[test]
    fn size_follows_the_screen_scale() {
        let anchor = beside_cursor(2200, 200, WORK, 2.0, false);
        assert_eq!(place(&anchor, 300.0, 100.0).w, 600);
        assert_eq!(max_size(&anchor), (MAX_WIDTH, 504.0));
    }

    #[test]
    fn morph_from_bubble_computes_logical_orb_offset() {
        // 1.0x right-docked 56x56 bubble at right edge of 1920px screen.
        let b_right = Rect { x: 1864, y: 500, w: 56, h: 56 };
        let r_right = Rect { x: 1552, y: 492, w: 360, h: 72 };
        assert_eq!(
            morph_from_bubble(b_right, r_right, 1.0),
            crate::models::MorphFrom { dx: 319.0, dy: 15.0, size: BUBBLE_ORB_SIZE }
        );

        // 1.0x left-docked 56x56 bubble at left edge.
        let b_left = Rect { x: 0, y: 500, w: 56, h: 56 };
        let r_left = Rect { x: 8, y: 492, w: 360, h: 72 };
        assert_eq!(
            morph_from_bubble(b_left, r_left, 1.0),
            crate::models::MorphFrom { dx: -1.0, dy: 15.0, size: BUBBLE_ORB_SIZE }
        );

        // 2.0x HiDPI scaling yields identical logical offset.
        let b_2x = Rect { x: 3728, y: 1000, w: 112, h: 112 };
        let r_2x = Rect { x: 3104, y: 984, w: 720, h: 144 };
        assert_eq!(
            morph_from_bubble(b_2x, r_2x, 2.0),
            crate::models::MorphFrom { dx: 319.0, dy: 15.0, size: BUBBLE_ORB_SIZE }
        );
    }
}
