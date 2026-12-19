import AppKit
import QuartzCore

/// How the joystick mode shows, under the row, where the fingers are against the point where the hold
/// ended: the dead zone (no movement), and the direction and speed of the row.
enum JoystickIndicatorStyle: String, CaseIterable, Identifiable {
    /// A track: a ring for the center, a dot for the fingers, a bar between them for the speed; a dot per Space above.
    case track
    /// A small black hole for the center, a star for the fingers, its tail the speed; a planet per Space on an orbit.
    case blackHole
    /// A strip with one small screen per Space, the current one lit, and the track under it.
    case spaceMap
    /// A line of planets, one per Space, through a ring; star streaks rush past on the side of travel.
    case warp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .track: return "Track"
        case .blackHole: return "Black hole"
        case .spaceMap: return "Map of Spaces"
        case .warp: return "Warp"
        }
    }
}

/// What the indicator shows at one moment.
struct JoystickState {
    /// The fingers from the center, in trackpad widths. Positive: the row goes to the next Space.
    var offset: CGFloat = 0
    /// The Space under the fingers, with a fraction while the row moves, and the number of Spaces.
    var focus: CGFloat = 0
    var count = 1
    /// False in the drag mode: only the Spaces, no fingers against a center.
    var showsFingers = true

    /// -1...1: how far the fingers are along the track, past the dead zone or not.
    var position: CGFloat {
        let reach = CGFloat(AppSettings.shared.activeDeadZone) + Config.joystickFullTravel
        return min(max(offset / reach, -1), 1)
    }

    /// -1...1, signed: the speed of the row against its full speed. 0 inside the dead zone.
    var speed: CGFloat {
        let distance = abs(offset) - CGFloat(AppSettings.shared.activeDeadZone)
        guard distance > 0 else { return 0 }
        let t = min(distance / Config.joystickFullTravel, 1)
        return (offset > 0 ? 1 : -1) * t * sqrt(t)
    }

    /// For the previews in the settings: on the way to the right, past the dead zone.
    static let sample = JoystickState(offset: 0.2, focus: 5.3, count: 8)
}

/// Draws the indicator. Used by the overlay every frame, and by the settings for the previews.
enum JoystickIndicator {
    static let size = CGSize(width: 300, height: 56)

    private static let accent = CGColor(srgbRed: 0.35, green: 0.78, blue: 0.98, alpha: 1)
    private static let warm = CGColor(srgbRed: 1, green: 0.62, blue: 0.38, alpha: 1)
    private static let violet = CGColor(srgbRed: 0.6, green: 0.4, blue: 0.95, alpha: 1)

    /// Draws `state` in `style`, centered in `bounds` (origin at the bottom left). `time` moves the warp streaks.
    static func draw(_ style: JoystickIndicatorStyle, _ state: JoystickState, in ctx: CGContext, bounds: CGRect, time: CFTimeInterval) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        switch style {
        case .track: drawTrack(state, ctx, center)
        case .blackHole: drawBlackHole(state, ctx, center)
        case .spaceMap: drawSpaceMap(state, ctx, center)
        case .warp: drawWarp(state, ctx, center, time)
        }
    }

    // MARK: Parts

    private static func plate(_ ctx: CGContext, _ rect: CGRect) {
        let path = CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.05, blue: 0.13, alpha: 0.75))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
        ctx.setLineWidth(1)
        ctx.strokePath()
    }

    private static func dot(_ ctx: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: CGColor) {
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }

    private static func ring(_ ctx: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: CGColor, width: CGFloat = 2) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }

    /// One colour per Space, so a Space keeps its planet.
    private static let planetColors: [CGColor] = [
        (1, 0.62, 0.38), (0.6, 0.4, 0.95), (0.48, 0.83, 0.48), (0.91, 0.82, 0.48),
        (0.95, 0.48, 0.66), (0.35, 0.78, 0.98), (0.44, 0.55, 1), (0.79, 0.54, 0.35),
    ].map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 1) }

    /// A lit ball: white highlight at the top left, its colour, dark at the far edge. `current` adds an accent ring.
    private static func planet(_ ctx: CGContext, _ index: Int, _ p: CGPoint, _ r: CGFloat, alpha: CGFloat = 1, current: Bool = false) {
        if current { ring(ctx, p, r + 2.2, accent, width: 1) }
        let color = planetColors[index % planetColors.count]
        let gradient = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 0.85), color, CGColor(srgbRed: 0.08, green: 0.08, blue: 0.16, alpha: 1)] as CFArray,
                                  locations: [0, 0.3, 1])!
        let light = CGPoint(x: p.x - 0.3 * r, y: p.y + 0.36 * r)
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        ctx.clip()
        ctx.drawRadialGradient(gradient, startCenter: light, startRadius: 0, endCenter: light, endRadius: 1.4 * r, options: [])
        ctx.restoreGState()
    }

    private static func bar(_ ctx: CGContext, from x0: CGFloat, to x1: CGFloat, y: CGFloat, height: CGFloat, _ color: CGColor) {
        guard abs(x1 - x0) > 0.5 else { return }
        let rect = CGRect(x: min(x0, x1), y: y - height / 2, width: abs(x1 - x0), height: height)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
        ctx.setFillColor(color)
        ctx.fillPath()
    }

    /// The fingers on a track, the same in every style that has one: the dead zone as a lighter patch, a
    /// ring at the center, a bar for the speed, and the fingers' dot.
    private static func fingers(_ s: JoystickState, _ ctx: CGContext, _ c: CGPoint, half: CGFloat) {
        guard s.showsFingers else { return }
        let dead = CGFloat(AppSettings.shared.activeDeadZone) / (CGFloat(AppSettings.shared.activeDeadZone) + Config.joystickFullTravel) * half
        bar(ctx, from: c.x - dead, to: c.x + dead, y: c.y, height: 6, CGColor(gray: 1, alpha: 0.12))
        let x = c.x + s.position * half
        let moving = s.speed != 0
        if moving { bar(ctx, from: c.x, to: x, y: c.y, height: 4, accent.copy(alpha: 0.8)!) }
        ring(ctx, c, 4.5, CGColor(gray: 1, alpha: 0.7), width: 1.5)
        dot(ctx, CGPoint(x: x, y: c.y), 4, moving ? accent : CGColor(gray: 1, alpha: 0.9))
    }

    // MARK: Styles

    /// A: a dot per Space over the track, the one under the fingers lit; under them the ring at the center,
    /// the dead zone as a lighter patch, the fingers' dot, and a bar for the speed.
    private static func drawTrack(_ s: JoystickState, _ ctx: CGContext, _ c: CGPoint) {
        let half: CGFloat = 110
        // Without the fingers' track the dots sit in the middle of a lower plate.
        let lift: CGFloat = s.showsFingers ? 8 : 0
        let height: CGFloat = s.showsFingers ? 38 : 24
        plate(ctx, CGRect(x: c.x - 130, y: c.y - height / 2, width: 260, height: height))
        let count = max(s.count, 1), lit = Int(s.focus.rounded())
        let gap = count > 1 ? min(13, 200 / CGFloat(count - 1)) : 0
        for i in 0..<count {
            let p = CGPoint(x: c.x + (CGFloat(i) - CGFloat(count - 1) / 2) * gap, y: c.y + lift)
            if i == lit {
                dot(ctx, p, 5, accent.copy(alpha: 0.18)!)
                dot(ctx, p, 3, accent)
            } else {
                // The next one lights up as the row gets near it.
                let near = max(0, 1 - abs(CGFloat(i) - s.focus))
                dot(ctx, p, 2, CGColor(gray: 1, alpha: 0.25 + 0.4 * near))
            }
        }
        fingers(s, ctx, CGPoint(x: c.x, y: c.y - 7), half: half)
    }

    /// D: a black hole with its disk at the center and one planet per Space on an orbit around it; the
    /// current planet is in front, the orbit turns as the row moves. The fingers are a star whose tail
    /// grows with the speed.
    private static func drawBlackHole(_ s: JoystickState, _ ctx: CGContext, _ c: CGPoint) {
        let rx: CGFloat = 92, ry: CGFloat = 15
        plate(ctx, CGRect(x: c.x - 130, y: c.y - 24, width: 260, height: 48))
        ctx.saveGState()
        ctx.setLineDash(phase: 0, lengths: [1, 2.5])
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.1))
        ctx.setLineWidth(0.5)
        ctx.strokeEllipse(in: CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry))
        ctx.restoreGState()

        let count = max(s.count, 1), lit = Int(s.focus.rounded())
        // depth 1 is the front (bottom of the orbit), -1 the back.
        let planets = (0..<count).map { i -> (i: Int, p: CGPoint, depth: CGFloat) in
            let a = (CGFloat(i) - s.focus) * 2 * .pi / CGFloat(count)
            return (i, CGPoint(x: c.x + rx * sin(a), y: c.y - ry * cos(a)), cos(a))
        }.sorted { $0.depth < $1.depth }
        func drawPlanet(_ q: (i: Int, p: CGPoint, depth: CGFloat)) {
            let near = (q.depth + 1) / 2
            planet(ctx, q.i, q.p, 2 + 2.8 * near, alpha: 0.45 + 0.55 * near, current: q.i == lit)
        }
        planets.filter { $0.depth < 0 }.forEach(drawPlanet)

        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: -0.2)
        ctx.scaleBy(x: 1, y: 0.38)
        for (r, color) in [(11.0, warm), (9, violet), (7, accent)] as [(CGFloat, CGColor)] {
            ring(ctx, .zero, r, color.copy(alpha: 0.6)!, width: 1.4)
        }
        ctx.restoreGState()
        dot(ctx, c, 3.5, CGColor(gray: 0, alpha: 1))

        let x = c.x + s.position * 62
        if s.showsFingers, s.speed != 0 {
            // The tail, from the hole to the star: thin and hot at the hole, wide and white at the star.
            let steps = 30
            for i in 0..<steps {
                let u = CGFloat(i) / CGFloat(steps - 1)
                let px = c.x + (x - c.x) * (0.15 + 0.85 * u)
                dot(ctx, CGPoint(x: px, y: c.y), 0.8 + 2.5 * u * abs(s.speed),
                    CGColor(srgbRed: 1, green: 0.62 + 0.3 * u, blue: 0.38 + 0.6 * u, alpha: 0.1 + 0.3 * u))
            }
        }
        if s.showsFingers {
            dot(ctx, CGPoint(x: x, y: c.y), 4.5, CGColor(gray: 1, alpha: 0.25))
            dot(ctx, CGPoint(x: x, y: c.y), 3, CGColor(gray: 1, alpha: 1))
        }

        planets.filter { $0.depth >= 0 }.forEach(drawPlanet)
    }

    /// E: one small screen per Space, the one under the fingers lit; under it the center tick, the fingers' dot and the speed bar.
    private static func drawSpaceMap(_ s: JoystickState, _ ctx: CGContext, _ c: CGPoint) {
        let count = max(s.count, 1)
        let gap: CGFloat = 5
        let w = min(22, (250 - CGFloat(count - 1) * gap) / CGFloat(count)), h: CGFloat = 14
        let total = CGFloat(count) * w + CGFloat(count - 1) * gap
        let half = max(total / 2, 60)
        let lift: CGFloat = s.showsFingers ? 4 : 0
        let height: CGFloat = s.showsFingers ? 40 : 28
        plate(ctx, CGRect(x: c.x - half - 16, y: c.y - height / 2, width: 2 * half + 32, height: height))
        let lit = Int(s.focus.rounded())
        for i in 0..<count {
            let rect = CGRect(x: c.x - total / 2 + CGFloat(i) * (w + gap), y: c.y - h / 2 + lift, width: w, height: h)
            // The lit screen, and a glow on the next one as the row gets near it.
            let near = max(0, 1 - abs(CGFloat(i) - s.focus))
            let color = i == lit ? accent : CGColor(gray: 1, alpha: 0.22 + 0.25 * near)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.setFillColor(color)
            ctx.fillPath()
        }
        fingers(s, ctx, CGPoint(x: c.x, y: c.y - 12), half: min(half, 110))
    }

    /// F: one planet per Space in a line through a ring at the center: the planet in the ring is the current
    /// Space, the line slides as the row moves, and star streaks rush past on the side of travel. The
    /// fingers' dot is on a short line under the ring.
    private static func drawWarp(_ s: JoystickState, _ ctx: CGContext, _ c: CGPoint, _ time: CFTimeInterval) {
        let height: CGFloat = s.showsFingers ? 40 : 28
        plate(ctx, CGRect(x: c.x - 130, y: c.y - height / 2, width: 260, height: height))
        let y = c.y + (s.showsFingers ? 4 : 0)
        // Streaks are decoration: none with Reduce Motion.
        if s.speed != 0, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let direction: CGFloat = s.speed > 0 ? 1 : -1
            let strength = abs(s.speed)
            // Fixed lanes; each streak runs outwards and starts again, faster with more speed.
            let lanes: [(dy: CGFloat, length: CGFloat, phase: Double)] = [(-7, 25, 0.1), (-4, 45, 0.5), (3, 35, 0.8), (6, 55, 0.3)]
            for lane in lanes {
                let cycle = (time * (0.8 + 2.4 * Double(strength)) + lane.phase).truncatingRemainder(dividingBy: 1)
                let start = 13 + CGFloat(cycle) * 65
                let x0 = c.x + direction * start
                let x1 = c.x + direction * min(start + lane.length * (0.4 + 0.6 * strength), 124)
                guard abs(x1 - x0) > 1 else { continue }
                let gradient = CGGradient(colorsSpace: nil, colors: [accent.copy(alpha: 0)!, CGColor(gray: 1, alpha: 0.4 + 0.6 * strength)] as CFArray, locations: [0, 1])!
                ctx.saveGState()
                ctx.clip(to: CGRect(x: min(x0, x1), y: y + lane.dy - 0.5, width: abs(x1 - x0), height: 1))
                ctx.drawLinearGradient(gradient, start: CGPoint(x: x0, y: 0), end: CGPoint(x: x1, y: 0), options: [])
                ctx.restoreGState()
            }
        }
        for i in 0..<max(s.count, 1) {
            let d = CGFloat(i) - s.focus
            guard abs(d) <= 5.2 else { continue }
            // It grows as it enters the ring, and fades towards the ends.
            planet(ctx, i, CGPoint(x: c.x + d * 23, y: y), 3.5 - 1.25 * min(abs(d), 1), alpha: max(0.15, 1 - abs(d) / 5))
        }
        ring(ctx, CGPoint(x: c.x, y: y), 7, CGColor(gray: 1, alpha: 0.75), width: 1.2)
        fingers(s, ctx, CGPoint(x: c.x, y: c.y - 12), half: 60)
    }

    /// A picture of `style` at the sample state, for the settings. Without `fingers`, as in the drag mode.
    static func preview(_ style: JoystickIndicatorStyle, fingers: Bool) -> NSImage {
        var state = JoystickState.sample
        state.showsFingers = fingers
        return NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(style, state, in: ctx, bounds: rect, time: 0.3)
            return true
        }
    }
}

/// The indicator under the row. It redraws itself when `state` changes.
final class JoystickIndicatorLayer: CALayer {
    var indicatorStyle = JoystickIndicatorStyle.track { didSet { setNeedsDisplay() } }
    var state = JoystickState() { didSet { setNeedsDisplay() } }

    override func draw(in ctx: CGContext) {
        JoystickIndicator.draw(indicatorStyle, state, in: ctx, bounds: bounds, time: CACurrentMediaTime())
    }
}
