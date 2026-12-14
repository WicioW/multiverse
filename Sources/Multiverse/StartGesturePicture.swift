import AppKit
import SwiftUI

/// Whether a row gesture runs now, from the start of the row until the switch is done.
final class GestureActivity: ObservableObject {
    static let shared = GestureActivity()
    @Published var busy = false
}

/// A short looping picture of how a start gesture goes: the fingers on the trackpad and the row above it.
/// A touch is plain dots, a tap glows for a moment, a press pushes the trackpad in; only "Hold still" has a ring.
struct StartGesturePicture: View {
    let gesture: StartGesture
    let key: StartKey
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var activity = GestureActivity.shared

    var body: some View {
        // Paused during a gesture: drawing it shares the main thread with the row, and the row stutters.
        TimelineView(.animation(paused: reduceMotion || activity.busy)) { timeline in
            Canvas { context, canvasSize in
                // Reduced motion: one still frame with the row out and the fingers on the trackpad.
                let t = reduceMotion ? 1.1 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.loop)
                let scale = min(canvasSize.width / Self.size.width, canvasSize.height / Self.size.height)
                context.withCGContext { ctx in
                    ctx.translateBy(x: (canvasSize.width - Self.size.width * scale) / 2, y: (canvasSize.height - Self.size.height * scale) / 2)
                    ctx.scaleBy(x: scale, y: scale)
                    Self.draw(gesture, key: key.symbol, at: t, in: ctx)
                }
            }
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// The picture is drawn in these points, with the origin at the top left, and scaled to fit.
    static let size = CGSize(width: 260, height: 150)
    static let loop = 3.4

    static let sky = CGColor(red: 0.12, green: 0.13, blue: 0.2, alpha: 1)
    static let accent = (r: 0.35, g: 0.78, b: 0.98)
    static func white(_ a: CGFloat) -> CGColor { CGColor(gray: 1, alpha: a) }
    static func blue(_ a: CGFloat) -> CGColor { CGColor(red: accent.r, green: accent.g, blue: accent.b, alpha: a) }

    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    /// 0 before `a`, 1 after `b`, eased between.
    static func phase(_ t: Double, _ a: Double, _ b: Double) -> CGFloat {
        let x = clamp((t - a) / (b - a))
        return CGFloat(x * x * (3 - 2 * x))
    }
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ k: CGFloat) -> CGFloat { a + (b - a) * k }


    private struct Script {
        var touches: [(down: Double, up: Double)]  // finger contacts
        var start: Double                          // the row appears
        var keyDown: (Double, Double)? = nil
        var press: Double? = nil
        var holdRing: (Double, Double)? = nil
    }


    private static func script(_ g: StartGesture) -> Script {
        switch g {
        case .hold: return Script(touches: [(0.3, 2.4)], start: 0.8, holdRing: (0.35, 0.8))
        case .tapHold: return Script(touches: [(0.25, 0.42), (0.62, 2.4)], start: 0.66)
        case .key: return Script(touches: [(0.55, 2.4)], start: 0.6, keyDown: (0.2, 2.55))
        case .press: return Script(touches: [(0.3, 2.4)], start: 0.82, press: 0.75)
        }
    }

    static func draw(_ g: StartGesture, key: String, at t: Double, in ctx: CGContext) {
        let tl = script(g)
        ctx.setFillColor(sky)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        // Fade in at the start of the loop and out at its end.
        ctx.setAlpha(min(phase(t, 0, 0.15), 1 - phase(t, 3.1, 3.4)))

        let padShift: CGFloat = g == .key ? 22 : 0
        let pad = CGRect(x: 70 + padShift, y: 80, width: 120, height: 58)
        let rowY: CGFloat = 40, cx: CGFloat = 130

        // The row: fans out from the current Space at the start, closes on the chosen one at the lift.
        let lift = tl.touches.last!.up
        let fan = phase(t, tl.start, tl.start + 0.2) * (1 - phase(t, lift, lift + 0.22))
        let k = phase(t, 1.2, 2.0)  // the drag: one Space to the right
        for i in -3...3 {
            let rel = CGFloat(i) - k
            let x = cx + rel * 28 * fan
            let near = max(0, 1 - abs(rel))
            let w = lerp(i == 0 || fan > 0 ? 60 : 60, 16 + 7 * near, fan)
            let h = lerp(36, 10 + 5 * near, fan)
            let visible: CGFloat = abs(rel) < 0.5 ? 1 : fan * fan * fan
            let lit = abs(rel) < 0.5
            let color = lit ? (k > 0.5 || fan > 0 ? blue(visible) : white(0.35 * visible)) : white(0.25 * visible)
            ctx.setFillColor(color)
            ctx.addPath(CGPath(roundedRect: CGRect(x: x - w / 2, y: rowY - h / 2, width: w, height: h),
                               cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()
        }

        // The trackpad, a slab with a visible side. A press pushes its top down onto the side, like a button.
        var pressDepth: CGFloat = 0
        if let p = tl.press { pressDepth = phase(t, p, p + 0.07) * (1 - phase(t, p + 0.45, p + 0.55)) }
        let side: CGFloat = 4
        ctx.setFillColor(white(0.13))
        ctx.addPath(CGPath(roundedRect: pad.offsetBy(dx: 0, dy: side), cornerWidth: 9, cornerHeight: 9, transform: nil))
        ctx.fillPath()
        let padRect = pad.offsetBy(dx: 0, dy: side * pressDepth)
        ctx.setFillColor(sky)
        ctx.addPath(CGPath(roundedRect: padRect, cornerWidth: 9, cornerHeight: 9, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(white(0.06 + 0.05 * pressDepth))
        ctx.setStrokeColor(pressDepth > 0.5 ? blue(1) : white(0.28))
        ctx.setLineWidth(1.5)
        ctx.addPath(CGPath(roundedRect: padRect, cornerWidth: 9, cornerHeight: 9, transform: nil))
        ctx.drawPath(using: .fillStroke)

        // The key, for "Hold a key".
        if let (down, up) = tl.keyDown {
            let pressed = phase(t, down, down + 0.08) * (1 - phase(t, up, up + 0.08))
            let cap = CGRect(x: 30, y: 94 + 2 * pressed, width: 32, height: 30)
            ctx.setFillColor(pressed > 0.5 ? blue(0.85) : white(0.14))
            ctx.setStrokeColor(white(0.35))
            ctx.addPath(CGPath(roundedRect: cap, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.drawPath(using: .fillStroke)
            let text = NSAttributedString(string: key, attributes: [
                .font: NSFont.systemFont(ofSize: 17, weight: .medium),
                .foregroundColor: pressed > 0.5 ? NSColor(cgColor: sky)! : NSColor.white,
            ])
            let size = text.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            text.draw(at: CGPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2))
            NSGraphicsContext.restoreGraphicsState()
        }

        // The fingers: three dots that land, rest or slide, and lift.
        let home = CGPoint(x: pad.midX + 14, y: pad.midY + 2 + side * pressDepth)
        let fx = home.x - 30 * k
        for touch in tl.touches {
            let landing = phase(t, touch.down, touch.down + 0.1)
            let gone = phase(t, touch.up, touch.up + 0.12)
            let alpha = landing * (1 - gone)
            guard alpha > 0 else { continue }
            let grow = 1 + 0.5 * (1 - landing) + 0.4 * gone
            // A tap (a short touch) glows; a touch that stays does not.
            if touch.up - touch.down < 0.3 {
                ctx.setFillColor(white(0.2 * alpha))
                ctx.fillEllipse(in: CGRect(x: fx - 24, y: home.y - 17, width: 48, height: 32))
            }
            for (dx, dy) in [(-11.0, 1.0), (0, -3), (11, 1)] as [(CGFloat, CGFloat)] {
                // Pressed fingers flatten.
                let rx = 5.2 * grow * (1 + 0.25 * pressDepth), ry = 5.2 * grow * (1 - 0.25 * pressDepth)
                ctx.setFillColor(white(0.92 * alpha))
                ctx.fillEllipse(in: CGRect(x: fx + dx - rx, y: home.y + dy - ry, width: 2 * rx, height: 2 * ry))
            }
        }

        // "Hold still": a ring fills around the resting fingers.
        if let (a, b) = tl.holdRing {
            let fill = CGFloat(clamp((t - a) / (b - a)))
            let fade = 1 - phase(t, b, b + 0.15)
            if fill > 0, fade > 0 {
                ctx.setStrokeColor(white(0.15 * fade))
                ctx.setLineWidth(2.5)
                ctx.strokeEllipse(in: CGRect(x: home.x - 22, y: home.y - 22, width: 44, height: 44))
                ctx.setStrokeColor(blue(fade))
                ctx.setLineCap(.round)
                ctx.addArc(center: home, radius: 22, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * fill, clockwise: false)
                ctx.strokePath()
            }
        }
    }
}
