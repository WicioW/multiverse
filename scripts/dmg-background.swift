// The picture behind the DMG window (scripts/make-dmg.sh): Multiverse as a star torn into Applications
// as a black hole, and below the steps of the first launch: Open Anyway and the two permissions.
// Writes background.png and background@2x.png into the folder given as argument.
// The window is 640 × 470; icon centers must match make-dmg.sh. Coordinates here are top-left, like Finder's.
import AppKit

let W: CGFloat = 640, H: CGFloat = 470, top: CGFloat = 220   // top: height of the icon area
let app = CGPoint(x: 160, y: 110), applications = CGPoint(x: 480, y: 110), icon: CGFloat = 96
// The night sky of the app icon, a little darker under the steps.
let sky = CGColor(srgbRed: 0.05, green: 0.05, blue: 0.13, alpha: 1)
let skyLow = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.10, alpha: 1)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

func render(scale: CGFloat, to path: String) {
    let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    /// Rect given from the top-left corner.
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: H - y - h, width: w, height: h) }
    /// A soft glow: a radial gradient from `inner` to transparent.
    func glow(_ center: CGPoint, _ radius: CGFloat, _ inner: CGColor) {
        let gradient = CGGradient(colorsSpace: nil, colors: [inner, inner.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    let sky2 = CGGradient(colorsSpace: nil, colors: [sky, skyLow] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky2, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: 0), options: [])

    // Stars from a fixed seed, so every build gives the same picture.
    var seed: UInt64 = 7
    func random() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    for _ in 0..<150 {
        let x = random() * W, y = random() * H, r = 0.3 + random() * random() * 1.3
        // Fainter where the steps are, so the text stays easy to read. (y counts from the bottom here.)
        let underText = y < H - top - 8
        ctx.setFillColor(CGColor(gray: 1, alpha: (0.25 + random() * 0.6) * (underText ? 0.35 : 1)))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    let hole = CGPoint(x: applications.x, y: H - applications.y)
    let star = CGPoint(x: app.x, y: H - app.y)
    // Nebula light around both.
    glow(star, 120, color(0.25, 0.45, 0.95, 0.22))
    glow(hole, 150, color(0.55, 0.30, 0.85, 0.22))

    // Jets: two faint beams out of the hole, up and down.
    ctx.saveGState()
    ctx.translateBy(x: hole.x, y: hole.y); ctx.rotate(by: 0.12)
    for direction in [1.0, -1.0] as [CGFloat] {
        let beam = CGGradient(colorsSpace: nil, colors: [color(0.75, 0.6, 1, 0.35), color(0.5, 0.35, 0.95, 0)] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.clip(to: CGRect(x: -7, y: direction > 0 ? 0 : -110, width: 14, height: 110))
        ctx.drawLinearGradient(beam, start: .zero, end: CGPoint(x: 0, y: 110 * direction), options: [])
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // The accretion disk: a tilted, flattened stack of rings, white-hot inside, orange, then violet and blue outside.
    // The folder icon covers the middle, the dark heart of the hole.
    glow(hole, 90, color(1, 0.85, 0.75, 0.35))
    ctx.saveGState()
    ctx.translateBy(x: hole.x, y: hole.y); ctx.rotate(by: -0.28); ctx.scaleBy(x: 1, y: 0.34)
    var radius: CGFloat = 44
    while radius < 128 {
        let t = (radius - 44) / 84
        let c: (CGFloat, CGFloat, CGFloat) = t < 0.25 ? (1, 0.95 - t, 0.85 - 1.5 * t) : t < 0.55 ? (1, 0.55, 0.35 + 0.3 * t) : (0.55 - 0.3 * t, 0.4, 0.95)
        ctx.setStrokeColor(color(c.0, c.1, c.2, 0.75 * (1 - t) + 0.08))
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        radius += 2.2
    }
    ctx.restoreGState()
    // The stream: torn from Multiverse (the star) and pulled in an arc onto the far side of the disk.
    // Thick and blue-white at the star, thin and hot where it joins the disk.
    let p0 = CGPoint(x: star.x + 40, y: star.y - 6), p1 = CGPoint(x: 270, y: star.y - 70)
    let p2 = CGPoint(x: 370, y: hole.y + 70), p3 = CGPoint(x: hole.x - 70, y: hole.y + 26)
    func bezier(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * u * p0.x + 3 * u * u * t * p1.x + 3 * u * t * t * p2.x + t * t * t * p3.x,
                       y: u * u * u * p0.y + 3 * u * u * t * p1.y + 3 * u * t * t * p2.y + t * t * t * p3.y)
    }
    for pass in 0..<2 {
        for i in 0..<220 {
            let t = CGFloat(i) / 219
            let point = bezier(t)
            let width = 15 * pow(1 - t, 1.3) + 1.5
            let warm = min(1, t * 1.4)
            if pass == 0 {
                ctx.setFillColor(color(0.45 + 0.5 * warm, 0.6, 1 - 0.55 * warm, 0.05))
                let r = width * 1.8
                ctx.fillEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
            } else {
                ctx.setFillColor(color(0.8 + 0.2 * warm, 0.9 - 0.25 * warm, 1 - 0.45 * warm, 0.16))
                let r = width * 0.55
                ctx.fillEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r))
            }
        }
    }
    // The star itself glows behind the app icon.
    glow(star, 75, color(0.7, 0.85, 1, 0.55))

    // Finder writes the icon names in black on a background picture, also in dark mode:
    // a light plate under each name (65 pt under the icon center).
    for (center, width) in [(app, 120.0), (applications, 108.0)] as [(CGPoint, CGFloat)] {
        ctx.addPath(CGPath(roundedRect: rect(center.x - width / 2, center.y + 54, width, 22), cornerWidth: 11, cornerHeight: 11, transform: nil))
        ctx.setFillColor(CGColor(gray: 0.95, alpha: 0.92)); ctx.fillPath()
    }
    // A thin line above the steps.
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.08)); ctx.fill(rect(48, top, W - 96, 1))

    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    func text(_ t: String, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular, white: CGFloat = 0.92, x: CGFloat = 48) {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        (t as NSString).draw(at: NSPoint(x: x, y: H - y - font.ascender + font.descender), withAttributes: [
            .font: font, .foregroundColor: NSColor(white: white, alpha: 1)])
    }
    text("First launch", 238, size: 15, weight: .semibold)
    // `notarized` as the second argument: macOS opens the app with no Open Anyway step.
    let notarized = CommandLine.arguments.dropFirst(2).first == "notarized"
    var steps: [(String, String)] = [
        ("Drag Multiverse to Applications and open it.", ""),
        ("macOS can't verify the app: click Done, then go to", "System Settings → Privacy & Security, scroll down, Open Anyway."),
        ("In System Settings → Privacy & Security turn Multiverse on in", "Screen & System Audio Recording, then Device Control and Data Access."),
        ("Multiverse restarts by itself.", "Then hold three fingers on the trackpad, and slide."),
    ]
    if notarized { steps.remove(at: 1) }
    var line: CGFloat = 266
    for (n, step) in steps.enumerated() {
        text("\(n + 1)", line, size: 13, weight: .semibold, white: 0.55)
        text(step.0, line, size: 13, x: 68)
        line += 19
        if !step.1.isEmpty {
            text(step.1, line, size: 13, white: 0.7, x: 68)
            line += 19
        }
        line += 6
    }
    text(notarized ? "Multiverse is notarized by Apple. Its code is open: github.com/WicioW/multiverse"
                   : "Multiverse isn't notarized by Apple. Its code is open: github.com/WicioW/multiverse",
         446, size: 11, white: 0.5)

    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let folder = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
render(scale: 1, to: "\(folder)/background.png")
render(scale: 2, to: "\(folder)/background@2x.png")
