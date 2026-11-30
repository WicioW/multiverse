// Renders the README and website pictures of Multiverse: docs/readme/demo.gif, hero.png, social.png.
// The row is drawn with the app's own layout math (TransitionMath, Config), so it moves like the app.
// The desktops are drawn here, not captured.
//
//   swiftc -O -parse-as-library Sources/Multiverse/Config.swift Sources/Multiverse/TransitionMath.swift \
//       scripts/readme/shots.swift -o .build/shots && .build/shots docs/readme
import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

private let screenW: CGFloat = 800
private let screenH: CGFloat = 500
private let canvas = CGSize(width: 880, height: 680)
private let screenOrigin = CGPoint(x: 40, y: 140) // bottom left of the screen, in the canvas
private let fps: Double = 25

// MARK: - Desktops

private struct Window {
    let rect: CGRect // fractions of the screen, origin at the top left
    let color: NSColor
}

private struct Desktop {
    let top: NSColor
    let bottom: NSColor
    let apps: String
    let windows: [Window]
}

private func c(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

private let desktops: [Desktop] = [
    Desktop(top: c(0x2B5FD9), bottom: c(0x7A4FD6), apps: "Safari",
            windows: [Window(rect: CGRect(x: 0.06, y: 0.1, width: 0.88, height: 0.74), color: c(0xF4F5F7))]),
    Desktop(top: c(0x1F8A70), bottom: c(0x9BD17A), apps: "Mail · Calendar",
            windows: [Window(rect: CGRect(x: 0.04, y: 0.1, width: 0.5, height: 0.72), color: c(0xF7F7F2)),
                      Window(rect: CGRect(x: 0.5, y: 0.16, width: 0.46, height: 0.66), color: c(0xFFFFFF))]),
    Desktop(top: c(0x232946), bottom: c(0x5B6EAE), apps: "Xcode",
            windows: [Window(rect: CGRect(x: 0.03, y: 0.08, width: 0.94, height: 0.78), color: c(0x1E1F24))]),
    Desktop(top: c(0xF29E4C), bottom: c(0xE8505B), apps: "Notes",
            windows: [Window(rect: CGRect(x: 0.2, y: 0.12, width: 0.6, height: 0.7), color: c(0xFFF8E1))]),
    Desktop(top: c(0xD7385E), bottom: c(0x6A0572), apps: "Music",
            windows: [Window(rect: CGRect(x: 0.08, y: 0.1, width: 0.84, height: 0.74), color: c(0x2A2A2E))]),
    Desktop(top: c(0x00A8CC), bottom: c(0x0C7B93), apps: "Messages · Slack",
            windows: [Window(rect: CGRect(x: 0.04, y: 0.12, width: 0.42, height: 0.7), color: c(0xFFFFFF)),
                      Window(rect: CGRect(x: 0.48, y: 0.08, width: 0.48, height: 0.76), color: c(0x3F0E40))]),
    Desktop(top: c(0x8E7DBE), bottom: c(0xF2C1D1), apps: "Figma",
            windows: [Window(rect: CGRect(x: 0.04, y: 0.08, width: 0.92, height: 0.78), color: c(0xEDEDF0))]),
    Desktop(top: c(0x0B0C10), bottom: c(0x45A29E), apps: "Terminal",
            windows: [Window(rect: CGRect(x: 0.14, y: 0.16, width: 0.72, height: 0.62), color: c(0x101214))]),
]

/// One desktop at full screen size: wallpaper, menu bar, windows, Dock.
private func drawDesktop(_ d: Desktop) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(screenW * 2), height: Int(screenH * 2), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: 2, y: 2)
    let gradient = CGGradient(colorsSpace: nil, colors: [d.top.cgColor, d.bottom.cgColor] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: screenH), end: CGPoint(x: screenW, y: 0), options: [])

    // Menu bar.
    ctx.setFillColor(NSColor(white: 1, alpha: 0.28).cgColor)
    ctx.fill(CGRect(x: 0, y: screenH - 16, width: screenW, height: 16))

    for w in d.windows {
        let r = CGRect(x: w.rect.minX * screenW, y: screenH - w.rect.maxY * screenH,
                       width: w.rect.width * screenW, height: w.rect.height * screenH)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor(white: 0, alpha: 0.35).cgColor)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.setFillColor(w.color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        // Title bar buttons.
        for (i, dot) in [c(0xFF5F57), c(0xFEBC2E), c(0x28C840)].enumerated() {
            ctx.setFillColor(dot.cgColor)
            ctx.fillEllipse(in: CGRect(x: r.minX + 12 + CGFloat(i) * 14, y: r.maxY - 18, width: 9, height: 9))
        }
        // Lines of content, light on a dark window and dark on a light one.
        let dark = w.color.brightnessComponent < 0.5
        ctx.setFillColor(NSColor(white: dark ? 1 : 0, alpha: 0.14).cgColor)
        var y = r.maxY - 46
        var i = 0
        while y > r.minY + 16 {
            let width = (r.width - 40) * [0.9, 0.7, 0.82, 0.55, 0.76][i % 5]
            ctx.addPath(CGPath(roundedRect: CGRect(x: r.minX + 20, y: y, width: width, height: 7), cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
            ctx.fillPath()
            y -= 20
            i += 1
        }
    }

    // Dock.
    let dock = CGRect(x: screenW / 2 - 150, y: 8, width: 300, height: 40)
    ctx.addPath(CGPath(roundedRect: dock, cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.setFillColor(NSColor(white: 1, alpha: 0.3).cgColor)
    ctx.fillPath()
    let icons = [c(0x3B82F6), c(0x22C55E), c(0xF59E0B), c(0xEF4444), c(0xA855F7), c(0x14B8A6), c(0x64748B)]
    for (i, color) in icons.enumerated() {
        let rect = CGRect(x: dock.minX + 14 + CGFloat(i) * 40, y: dock.minY + 6, width: 28, height: 28)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }
    return ctx.makeImage()!
}

private let images = desktops.map(drawDesktop)

/// The desktop the gesture starts on, blurred and darker, as the app draws it behind the row.
private func backdrop(of image: CGImage) -> CGImage {
    let small = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: 0.08, y: 0.08))
    let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: Double(Config.backdropBlur)).cropped(to: small.extent)
    return CIContext().createCGImage(blurred, from: small.extent)!
}

// MARK: - One frame

private struct State {
    /// Fractional index of the desktop under the fingers.
    var focus: CGFloat
    /// 0: full screen, 1: the row.
    var spread: CGFloat
    /// Fingers on the trackpad: 0 none, 1 down.
    var fingers: CGFloat
    /// 0...1, the hold before the row appears.
    var hold: CGFloat
    /// The desktop the gesture started on, for the backdrop.
    var start: Int
}

private func render(_ s: State, backdrops: [Int: CGImage]) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    ctx.setFillColor(c(0x0E1015).cgColor)
    ctx.fill(CGRect(origin: .zero, size: canvas))

    // Laptop body around the screen.
    let bezel = CGRect(x: screenOrigin.x - 12, y: screenOrigin.y - 12, width: screenW + 24, height: screenH + 24)
    ctx.addPath(CGPath(roundedRect: bezel, cornerWidth: 22, cornerHeight: 22, transform: nil))
    ctx.setFillColor(c(0x050506).cgColor)
    ctx.fillPath()
    ctx.addPath(CGPath(roundedRect: bezel, cornerWidth: 22, cornerHeight: 22, transform: nil))
    ctx.setStrokeColor(c(0x2A2C33).cgColor)
    ctx.setLineWidth(1.5)
    ctx.strokePath()

    let screen = CGRect(origin: screenOrigin, size: CGSize(width: screenW, height: screenH))
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 12, cornerHeight: 12, transform: nil))
    ctx.clip()

    if s.spread <= 0.001 && abs(s.focus - s.focus.rounded()) < 0.001 {
        ctx.draw(images[Int(s.focus.rounded())], in: screen)
    } else {
        ctx.draw(backdrops[s.start]!, in: screen)
        ctx.setFillColor(NSColor(white: 0, alpha: Config.backdropDim).cgColor)
        ctx.fill(screen)

        let gap = Config.gap / screenW
        // Far ones first, so the one under the fingers is on top.
        let order = desktops.indices.sorted { abs(CGFloat($0) - s.focus) > abs(CGFloat($1) - s.focus) }
        for i in order {
            let offset = CGFloat(i) - s.focus
            let place = TransitionMath.dockLayout(offset: offset, spread: s.spread, gap: gap)
            let magnify = TransitionMath.dockMagnify(offset: offset) * s.spread
            let w = screenW * place.scale
            let h = screenH * place.scale
            let center = CGPoint(x: screen.midX + place.x * screenW, y: screen.midY)
            let rect = CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
            guard rect.maxX > screen.minX, rect.minX < screen.maxX else { continue }
            let radius = 12 * max(place.scale, 0.5)
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 30, color: NSColor(white: 0, alpha: 0.5 * magnify).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.draw(images[i], in: rect)
            ctx.setFillColor(NSColor(white: 0, alpha: Config.dockDim * min(abs(offset), 1) * s.spread).cgColor)
            ctx.fill(rect)
            ctx.restoreGState()

            // The app names under the screen.
            let alpha = s.spread * s.spread
            if alpha > 0.02 {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                let font = NSFont.systemFont(ofSize: Config.dockLabelFontSize * (0.85 + 0.25 * magnify), weight: .medium)
                let shadow = NSShadow()
                shadow.shadowColor = NSColor(white: 0, alpha: 0.6)
                shadow.shadowBlurRadius = 3
                let text = NSAttributedString(string: desktops[i].apps, attributes: [
                    .font: font, .foregroundColor: NSColor(white: 1, alpha: alpha), .paragraphStyle: style, .shadow: shadow,
                ])
                let labelW = max(w, 140)
                text.draw(in: CGRect(x: center.x - labelW / 2, y: rect.minY - 26, width: labelW, height: 20))
            }
        }
    }
    ctx.restoreGState()

    // Trackpad with the three fingers. With natural scrolling the fingers move against the row.
    let pad = CGRect(x: canvas.width / 2 - 150, y: 22, width: 300, height: 96)
    ctx.addPath(CGPath(roundedRect: pad, cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.setFillColor(c(0x1B1D23).cgColor)
    ctx.fillPath()
    ctx.addPath(CGPath(roundedRect: pad, cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.setStrokeColor(c(0x30333B).cgColor)
    ctx.setLineWidth(1)
    ctx.strokePath()
    if s.fingers > 0.01 {
        // From the right part of the trackpad to the left part over the whole slide.
        let slid = (s.focus - CGFloat(s.start)) / (slideTo - CGFloat(s.start))
        let cx = pad.midX + pad.width * 0.28 - slid * pad.width * 0.56
        let cy = pad.midY
        for dx in [-26.0, 0, 26.0] {
            let dot = CGRect(x: cx + dx - 11, y: cy - 11 + (dx == 0 ? 6 : 0), width: 22, height: 22)
            ctx.setFillColor(NSColor(white: 1, alpha: 0.85 * s.fingers).cgColor)
            ctx.fillEllipse(in: dot)
        }
        if s.hold > 0, s.hold < 1 {
            // The 0.3 s hold, as a ring that fills.
            ctx.setStrokeColor(c(0x5AC8FA).withAlphaComponent(s.fingers).cgColor)
            ctx.setLineWidth(3)
            ctx.setLineCap(.round)
            ctx.addArc(center: CGPoint(x: cx, y: cy + 2), radius: 46, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * s.hold, clockwise: true)
            ctx.strokePath()
        }
    }
    NSGraphicsContext.current = nil
    return ctx.makeImage()!
}

// MARK: - The story

private func ease(_ t: CGFloat) -> CGFloat {
    let x = min(max(t, 0), 1)
    return x * x * (3 - 2 * x)
}

/// State at a time in seconds: hold on desktop 1, fan out, slide to desktop 6, lift, land.
private let slideTo: CGFloat = 6

private func state(at t: Double) -> State {
    let from: CGFloat = 1
    let to = slideTo
    func span(_ a: Double, _ b: Double) -> CGFloat { ease(CGFloat((t - a) / (b - a))) }
    let down = span(0.4, 0.55)
    let hold = CGFloat(min(max((t - 0.55) / Config.holdDelay, 0), 1))
    let fanOut = span(0.85, 0.85 + Double(Config.dockSpreadDuration) * 1.6)
    let slide = span(1.3, 3.1)
    let lift = span(3.5, 3.6)
    let land = span(3.5, 3.5 + Double(Config.dockSpreadDuration) * 1.8)
    return State(
        focus: from + (to - from) * slide,
        spread: fanOut * (1 - land),
        fingers: down * (1 - lift),
        hold: t < 0.85 ? hold : 0,
        start: Int(from)
    )
}

@main
enum Shots {
    static func main() throws {
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/readme")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let backdrops = [1: backdrop(of: images[1])]

        // The GIF: 4.8 s, then it starts again.
        let duration = 4.8
        let count = Int(duration * fps)
        let gifURL = out.appendingPathComponent("demo.gif") as CFURL
        let gif = CGImageDestinationCreateWithURL(gifURL, UTType.gif.identifier as CFString, count, nil)!
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for i in 0..<count {
            CGImageDestinationAddImage(gif, render(state(at: Double(i) / fps), backdrops: backdrops), frameProps)
        }
        guard CGImageDestinationFinalize(gif) else { throw CocoaError(.fileWriteUnknown) }

        // The still for the top of the README: the row, with one desktop under the fingers.
        let heroState = State(focus: 4, spread: 1, fingers: 1, hold: 0, start: 1)
        try png(render(heroState, backdrops: backdrops), out.appendingPathComponent("hero.png"))

        // The link preview (1280×640): the same still in the middle of a wider picture.
        let social = CGContext(data: nil, width: 1280, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        social.setFillColor(c(0x0E1015).cgColor)
        social.fill(CGRect(x: 0, y: 0, width: 1280, height: 640))
        let still = render(heroState, backdrops: backdrops)
        let h: CGFloat = 640
        let w = h * canvas.width / canvas.height
        social.draw(still, in: CGRect(x: (1280 - w) / 2, y: 0, width: w, height: h))
        try png(social.makeImage()!, out.appendingPathComponent("social.png"))
        print("wrote demo.gif (\(count) frames), hero.png, social.png to \(out.path)")
    }

    static func png(_ image: CGImage, _ url: URL) throws {
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
