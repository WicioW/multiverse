import CoreGraphics

/// The math of the row, in one place. The real row and the README pictures (`scripts/readme/shots.swift`)
/// both use these functions, so the pictures cannot drift away from the real thing.
enum TransitionMath {
    // MARK: Dock

    // While the fingers are down the spaces fan out into a row of small screens. The screen nearest the
    // fingers grows, and its neighbours less, like icons in the Dock with magnification. `spread` goes from
    // 0 (each screen full size, side by side, as at rest) to 1 (the row). `offset` is the number of steps a
    // screen is from the point under the fingers.

    /// 1 under the fingers, falling smoothly to 0 at `Config.dockMagnifyRadius` steps away.
    static func dockMagnify(offset: CGFloat) -> CGFloat {
        let x = min(abs(offset) / Config.dockMagnifyRadius, 1)
        return 1 - x * x * (3 - 2 * x)
    }

    /// The size of a screen in the row, where 1 is full size.
    static func dockRowScale(offset: CGFloat) -> CGFloat {
        Config.dockSmallScale + (Config.dockFocusScale - Config.dockSmallScale) * dockMagnify(offset: offset)
    }

    /// Where the centre of a screen is in the row, from the middle of the display, in display widths.
    /// Each bit of the row is as wide as the screen there, so grown screens push their neighbours aside.
    static func dockRowPosition(offset: CGFloat) -> CGFloat {
        let steps = max(1, Int(abs(offset) * 24))
        let step = offset / CGFloat(steps)
        var x: CGFloat = 0
        for i in 0..<steps {
            x += (dockRowScale(offset: (CGFloat(i) + 0.5) * step) + Config.dockGap) * step
        }
        return x
    }

    /// Scale and position (in display widths) of a screen, between full size side by side and the row.
    /// `gap` is the gap between full-size screens, in display widths.
    static func dockLayout(offset: CGFloat, spread: CGFloat, gap: CGFloat) -> (scale: CGFloat, x: CGFloat) {
        let s = min(max(spread, 0), 1)
        let e = s * s * (3 - 2 * s)
        let scale = 1 + (dockRowScale(offset: offset) - 1) * e
        let x = offset * (1 + gap) + (dockRowPosition(offset: offset) - offset * (1 + gap)) * e
        return (scale, x)
    }

    // MARK: Snap

    /// True when the snap is over. `progress` is the distance to the resting position.
    static func isSettled(progress: CGFloat, velocity: CGFloat) -> Bool {
        abs(progress) < 0.001 && abs(velocity) < 0.02
    }

    /// Moves the snap spring forward by `delta` seconds. The spring pulls `progress` to 0.
    /// `response` is the spring response in seconds, `speed` the speed setting.
    /// `limit` is the largest distance there is a picture for.
    static func stepSpring(
        progress: inout CGFloat, velocity: inout CGFloat, delta: CGFloat,
        response: CGFloat = Config.springResponse, speed: CGFloat, limit: CGFloat = 1
    ) {
        let omega = 2 * CGFloat.pi / response * speed
        let stiffness = omega * omega
        let damping = 2 * Config.springDamping * omega
        // Small fixed steps keep the integration stable at any refresh rate.
        var remaining = delta
        while remaining > 0 {
            let step = min(remaining, 0.002)
            velocity += (-stiffness * progress - damping * velocity) * step
            progress += velocity * step
            remaining -= step
        }
        progress = min(max(progress, -limit), limit)
    }
}
