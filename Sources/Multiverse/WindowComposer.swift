import AppKit
import os

private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "compose")

/// Makes a fresh picture of each Space that is not on screen, from its windows.
///
/// macOS composes only the Space on screen, so there is no picture of the others to capture. But the apps
/// keep drawing into their windows on those Spaces, and the window server keeps each window's picture.
/// So a Space is drawn here: its wallpaper, then its windows from back to front, each from a fresh capture,
/// then the Dock from the picture of the current Space. The menu bar is left out: its color is different on each
/// Space, and one from another Space changes color when the user arrives.
///
/// Windows that cannot be captured are left out, and so are windows whose app asked not to be captured
/// (sharing type none). The pictures stay in memory, like the rest of the app's pictures.
enum WindowComposer {
    private typealias WindowListImageFn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    private static let windowListImage: WindowListImageFn? = {
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(pointer, to: WindowListImageFn.self)
    }()

    /// Composes run one at a time here, so `knownWindows` needs no lock.
    private static let queue = DispatchQueue(label: "io.github.wiciow.multiverse.compose", qos: .userInitiated)
    /// Each window as the last composition that could place it saw it. At times, for a few seconds, the window
    /// server lists the windows of other Spaces without a usable place (no Space, or off the display), and a
    /// composition then draws only wallpapers. A window rarely moves, so its last good answer stands in.
    private static var knownWindows: [UInt32: Known] = [:]
    /// Every window's frame as the last composition saw it, moving or not. A window that stands where it stood
    /// then has stopped: a moved window that stays put is believed, a sliding one is not.
    private static var seenFrames: [UInt32: CGRect] = [:]
    /// The frames of `knownWindows`, for `windowsInPlace` on the main thread.
    private static let placedLock = NSLock()
    private static var placed: [UInt32: CGRect] = [:]

    /// While macOS slides between Spaces it moves every window sideways: same size, same height on the screen.
    private static func slid(_ frame: CGRect, from old: CGRect) -> Bool {
        frame.size == old.size && abs(frame.minY - old.minY) < 1 && abs(frame.minX - old.minX) >= 1
    }

    /// Some apps (Fork, for one) stop drawing a window while its Space is off screen, so its capture fails
    /// there. For those windows only, the last good picture stands in: taken while the window was on screen,
    /// kept in memory, forgotten when the window closes.
    private static var failing: Set<UInt32> = []
    private static var lastPictures: [UInt32: CGImage] = [:]

    private struct Known {
        let frame: CGRect
        let spaces: [UInt64]
        let owner: String
    }

    private struct Item {
        let number: UInt32
        let frame: CGRect // global, top-left origin, in points
        let owner: String
    }

    private static func capture(_ number: UInt32) -> CGImage? {
        let ignoreFraming: UInt32 = 1 << 0
        let nominalResolution: UInt32 = 1 << 4
        let includingWindow: UInt32 = 1 << 3
        guard let image = windowListImage?(.null, includingWindow, number, ignoreFraming | nominalResolution)?
            .takeRetainedValue(), image.width > 1 else { return nil }
        return image
    }

    /// The desktop picture as macOS draws it, on `space` when that Space has its own. The file that macOS reports
    /// (`desktopImageURL`) is the default picture when the user has a moving wallpaper. Nil when macOS has no such
    /// window: the file is used then.
    static func wallpaper(on space: UInt64? = nil, display: CGRect) -> CGImage? {
        guard let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let numbers = windows.compactMap { window -> UInt32? in
            // By the window's name: the owner's name is in the user's language.
            guard window[kCGWindowName as String] as? String == "Offscreen Wallpaper Window",
                  let frame = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  frame == display else { return nil }
            return window[kCGWindowNumber as String] as? UInt32
        }
        let own = space.flatMap { space in numbers.first { Spaces.spaces(ofWindow: Int($0)).contains(space) } }
        return (own ?? numbers.first).flatMap(capture)
    }

    /// The drawn part of a stale picture, or nil. An app on a Space that is not on screen does not redraw when
    /// its window grows (a full screen window moved to a bigger display): the picture has the old content in the
    /// top left corner and one flat color to the right and below it. That part, stretched to the window, looks
    /// like the app. A real window almost never has a flat band down its whole right side and across its whole
    /// bottom, both at once.
    private static func staleCrop(_ image: CGImage) -> CGImage? {
        let step = 8  // pixels per sample; the crop is at most this far off
        let w = image.width / step, h = image.height / step
        guard w > 50, h > 50 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Row 0 is the top. The flat color is the bottom right corner's.
        let corner = ((h - 1) * w + (w - 1)) * 4
        var right = 0, bottom = 0
        for row in 0..<h {
            for column in 0..<w {
                let i = (row * w + column) * 4
                let d = abs(Int(pixels[i]) - Int(pixels[corner])) + abs(Int(pixels[i + 1]) - Int(pixels[corner + 1]))
                    + abs(Int(pixels[i + 2]) - Int(pixels[corner + 2]))
                if d > 6 {
                    right = max(right, column + 1)
                    bottom = max(bottom, row + 1)
                }
            }
        }
        // Both bands at least 5% of the window, and the old part at least a fifth of it.
        guard right < w * 95 / 100, bottom < h * 95 / 100, right > w / 5, bottom > h / 5 else { return nil }
        return image.cropping(to: CGRect(x: 0, y: 0, width: min(right * step, image.width), height: min(bottom * step, image.height)))
    }

    /// False while macOS slides between Spaces (a swipe in progress, or the seconds after a switch): the windows
    /// of the Spaces then stand off the display, so a picture of the screen shows the slide. Only the windows on
    /// this display's Spaces count: the windows of another display are always off this one.
    static func windowsInPlace(_ layout: SpaceLayout) -> Bool {
        let display = CGDisplayBounds(layout.screen.displayID)
        guard let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return true }
        let placed = placedLock.withLock { Self.placed }
        var inPlace = 0, off = 0, sliding = 0
        for window in windows {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  let number = window[kCGWindowNumber as String] as? Int,
                  let frame = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  frame.width >= 40, frame.height >= 40,
                  Spaces.spaces(ofWindow: number).contains(where: layout.spaceIDs.contains)
            else { continue }
            if frame.intersects(display) { inPlace += 1 } else { off += 1 }
            if let old = placed[UInt32(number)], slid(frame, from: old) { sliding += 1 }
        }
        return off <= inPlace && sliding < 2
    }

    /// True when a tenth or more of the picture is fully transparent. A window caught half off the display while
    /// macOS slides between Spaces comes out like that: only the part that was on the display is drawn.
    private static func hasHoles(_ image: CGImage) -> Bool { clearShare(image) >= 10 }

    /// The share of the picture, in percent, that is fully transparent, from a sample every 16 pixels.
    private static func clearShare(_ image: CGImage) -> Int {
        let step = 16
        let w = image.width / step, h = image.height / step
        guard w > 4, h > 4 else { return 0 }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let clear = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] == 0 }.count
        return clear * 100 / (w * h)
    }

    /// Pictures of `spaceIDs`, made off the main thread. `displaySpaces` are all the Spaces of the display. `wallpaper` is the background; `current` (the picture
    /// of the Space on screen) gives the Dock when `includesDock`. `completion` runs on the main
    /// thread, with the number of windows found on those Spaces (captured or not), and whether the window server
    /// had the windows in place (false: most windows stood off the display, as for a few seconds after a switch,
    /// and their pictures may come out empty), and the Spaces with a window picture that has holes.
    static func compose(
        spaceIDs: Set<UInt64>, displaySpaces: Set<UInt64>, screen: NSScreen, wallpaper: CGImage?, current: CGImage?, includesDock: Bool,
        completion: @escaping ([UInt64: Snapshot], Int, Bool, Set<UInt64>) -> Void
    ) {
        let display = CGDisplayBounds(screen.displayID)
        let size = screen.frame.size
        // The strip of the Dock, in points from the bottom of the screen.
        let dockStrip = CGRect(x: 0, y: 0, width: size.width, height: screen.visibleFrame.minY - screen.frame.minY)
        let ownPID = ProcessInfo.processInfo.processIdentifier

        queue.async {
            let started = CFAbsoluteTimeGetCurrent()
            guard let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
            else { return }

            // Front to back, as the window server lists them.
            var bySpace: [UInt64: [Item]] = [:]
            var layer0 = 0, withSpace = 0, remembered = 0
            var hidden = 0, small = 0, offDisplay = 0, noSpace = 0
            var fresh: [UInt32: Known] = [:]
            // Hidden switch for chasing empty pictures: defaults write io.github.wiciow.multiverse debugLog -bool true
            let debug = UserDefaults.standard.bool(forKey: "debugLog")
            var offList: [String] = []
            // Two or more windows moved sideways since the last composition, and still moving: macOS is sliding.
            // Their frames now are wrong, so they are placed where they stood.
            var frames: [UInt32: CGRect] = [:]
            for window in windows {
                guard (window[kCGWindowLayer as String] as? Int) == 0,
                      let number = window[kCGWindowNumber as String] as? UInt32,
                      let frame = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) })
                else { continue }
                frames[number] = frame
            }
            let moving = frames.filter { number, frame in
                guard let known = knownWindows[number] else { return false }
                return slid(frame, from: known.frame) && seenFrames[number] != frame
            }
            let sliding = moving.count >= 2
            seenFrames = frames
            for window in windows {
                guard (window[kCGWindowLayer as String] as? Int) == 0 else { continue }
                layer0 += 1
                guard (window[kCGWindowSharingState as String] as? Int ?? 1) != 0,
                      (window[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                      let number = window[kCGWindowNumber as String] as? UInt32,
                      Spaces.isOpen(windowNumber: Int(number))
                else { continue }
                let frame = (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
                var known: Known?
                if (window[kCGWindowAlpha as String] as? Double ?? 0) <= 0 {
                    hidden += 1
                } else if let frame, frame.width >= 40, frame.height >= 40 {
                    let spaces = Spaces.spaces(ofWindow: Int(number))
                    if sliding, moving[number] != nil {
                        offDisplay += 1
                    } else if !spaces.isEmpty, displaySpaces.isDisjoint(with: spaces) {
                        // On another display, where it belongs: remembered for a row there, not counted here.
                        known = Known(frame: frame, spaces: spaces, owner: window[kCGWindowOwnerName as String] as? String ?? "?")
                    } else if !frame.intersects(display) {
                        offDisplay += 1
                        if debug {
                            let owner = window[kCGWindowOwnerName as String] as? String ?? "?"
                            let spaces = spaces.map(String.init).joined(separator: ",")
                            offList.append("\(owner) at \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) on [\(spaces)]\(knownWindows[number] == nil ? "" : " remembered")")
                        }
                    } else {
                        if spaces.isEmpty {
                            noSpace += 1
                        } else {
                            withSpace += 1
                            known = Known(frame: frame, spaces: spaces, owner: window[kCGWindowOwnerName as String] as? String ?? "?")
                        }
                    }
                } else {
                    small += 1
                }
                // shortcut: a window hidden for good (its app hidden) keeps being drawn from its last good answer
                // until it closes; tell the two apart if that shows up in the pictures.
                if known == nil, let last = knownWindows[number] {
                    known = last
                    if !displaySpaces.isDisjoint(with: last.spaces) { remembered += 1 }
                }
                guard let known else { continue }
                fresh[number] = known
                for space in known.spaces where spaceIDs.contains(space) {
                    bySpace[space, default: []].append(Item(number: number, frame: known.frame, owner: known.owner))
                }
            }
            // Windows that are gone are forgotten.
            knownWindows = fresh
            placedLock.withLock { placed = fresh.mapValues(\.frame) }
            failing.formIntersection(fresh.keys)
            lastPictures = lastPictures.filter { fresh[$0.key] != nil }
            // A failing window on the Space on screen can be captured now: keep that picture for later.
            for number in failing where !(fresh[number]?.spaces.contains(where: spaceIDs.contains) ?? true) {
                if let image = capture(number) { lastPictures[number] = image }
            }

            var result: [UInt64: Snapshot] = [:]
            var captured = 0
            var missed: [String] = []
            var pictured = 0
            var staleList: [String] = []
            var holed: Set<UInt64> = []
            let fullScreen = Spaces.fullScreenSpaces()
            for space in spaceIDs {
                guard let context = CGContext(
                    data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                ) else { continue }
                let bounds = CGRect(origin: .zero, size: size)
                if fullScreen.contains(space) {
                    // macOS shows black around a full screen app, beside the notch too.
                    context.setFillColor(CGColor(gray: 0, alpha: 1))
                    context.fill(bounds)
                } else if let wallpaper = Self.wallpaper(on: space, display: display) ?? wallpaper {
                    context.draw(wallpaper, in: bounds)
                } else {
                    context.setFillColor(CGColor(gray: 0.11, alpha: 1))
                    context.fill(bounds)
                }
                // Back to front.
                for item in (bySpace[space] ?? []).reversed() {
                    var image: CGImage
                    if let fresh = capture(item.number) {
                        image = fresh
                        if failing.contains(item.number) { lastPictures[item.number] = fresh }
                    } else if let last = lastPictures[item.number] {
                        image = last
                        pictured += 1
                    } else {
                        failing.insert(item.number)
                        missed.append(item.owner)
                        continue
                    }
                    captured += 1
                    // Thin bars (a browser's toolbar, a title bar) are partly clear by design: only big windows count.
                    if item.frame.width >= 600, item.frame.height >= 400, hasHoles(image) {
                        holed.insert(space)
                        if debug {
                            staleList.append("\(item.owner) \(item.number) on \(space) at \(Int(item.frame.minX)),\(Int(item.frame.minY)) "
                                + "\(Int(item.frame.width))x\(Int(item.frame.height)) has holes: \(clearShare(image))% clear")
                        }
                    }
                    if item.frame.width >= 600, item.frame.height >= 400, let crop = staleCrop(image) {
                        if debug { staleList.append("\(item.owner) on \(space) drawn \(crop.width)x\(crop.height) of \(image.width)x\(image.height)") }
                        image = crop
                    }
                    // Global top-left points to this context's bottom-left points.
                    let x = item.frame.minX - display.minX
                    let y = size.height - (item.frame.minY - display.minY) - item.frame.height
                    context.saveGState()
                    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.35))
                    context.draw(image, in: CGRect(x: x, y: y, width: item.frame.width, height: item.frame.height))
                    context.restoreGState()
                }
                if includesDock, !fullScreen.contains(space), let current {
                    // The Dock is the same on every desktop: take it from the one on screen.
                    let scale = CGFloat(current.width) / size.width
                    let bottom = CGRect(x: 0, y: CGFloat(current.height) - dockStrip.height * scale,
                                        width: CGFloat(current.width), height: dockStrip.height * scale)
                    if dockStrip.height > 0, let strip = current.cropping(to: bottom) {
                        context.draw(strip, in: dockStrip)
                    }
                }
                if let image = context.makeImage() {
                    result[space] = Snapshot(image: image, includesDock: includesDock)
                }
            }
            let ms = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
            DispatchQueue.main.async {
                let names = missed.isEmpty ? "" : ": " + missed.joined(separator: ", ")
                log.notice("composed \(result.count) spaces from \(captured) windows (\(missed.count) not captured\(names, privacy: .public)) in \(ms) ms; listed \(windows.count), layer 0 \(layer0), with a Space \(withSpace); left out: hidden \(hidden), small \(small), off display \(offDisplay), no Space \(noSpace); remembered \(remembered), last pictures \(pictured)")
                if debug {
                    let counts = spaceIDs.sorted().map { "\($0): \(bySpace[$0]?.count ?? 0)" }.joined(separator: ", ")
                    log.notice("debug: display \(Int(display.minX)),\(Int(display.minY)) \(Int(display.width))x\(Int(display.height)); windows per Space \(counts, privacy: .public); off display: \(offList.joined(separator: "; "), privacy: .public)")
                    log.notice("debug: stale pictures stretched: \(staleList.joined(separator: "; "), privacy: .public)")
                }
                completion(result, captured + missed.count, !sliding && remembered <= withSpace, holed)
            }
        }
    }
}
