import RitalAICore
import SwiftUI

/// Pops out of its origin with a soft overshoot, folds back without one. `progress` runs linearly.
struct MenuEntrance: ViewModifier, Animatable {
    var progress: Double
    let closing: Bool
    let origin: UnitPoint
    /// Where it comes from, relative to where it settles.
    let slide: CGSize

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = progress
        let grown = closing ? t : Springs.bounce(t)
        let from = closing ? 0.7 : 0.5
        let scale = from + (1 - from) * grown
        let alpha = closing ? t * t * (3 - 2 * t) : min(t * 3, 1)
        return content
            .scaleEffect(scale, anchor: origin)
            .offset(x: slide.width * (1 - grown), y: slide.height * (1 - grown))
            .opacity(alpha)
    }
}

/// The grid icons pop on one after the other.
struct IconPop: ViewModifier, Animatable {
    var clock: Double
    let index: Int

    var animatableData: Double {
        get { clock }
        set { clock = newValue }
    }

    func body(content: Content) -> some View {
        // Long lists still finish together: later tiles stop queueing.
        let t = min(max((clock - Double(min(index, 8)) * 0.05) / 0.6, 0), 1)
        return content
            .scaleEffect(0.2 + 0.8 * Springs.bounce(t))
            .opacity(min(t * 3, 1))
    }
}
