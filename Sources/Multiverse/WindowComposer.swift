import AppKit
import os

private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "compose")

/// Makes a fresh picture of each Space that is not on screen, from its windows.
///
/// macOS composes only the Space on screen, so there is no picture of the others to capture. But the apps
/// keep drawing into their windows on those Spaces, and the window server keeps each window's picture.
/// So a Space is drawn here: its wallpaper, then its windows from back to front, each from a fresh capture,
/// then the menu bar and the Dock from the picture of the current Space.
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

    /// Pictures of `spaceIDs`, made off the main thread. `wallpaper` is the background; `current` (the picture
    /// of the Space on screen) gives the menu bar and the Dock when `includesDock`. `completion` runs on the main
    /// thread, with the number of windows found on those Spaces (captured or not).
    static func compose(
        spaceIDs: Set<UInt64>, screen: NSScreen, wallpaper: CGImage?, current: CGImage?, includesDock: Bool,
        completion: @escaping ([UInt64: Snapshot], Int) -> Void
    ) {
        let display = CGDisplayBounds(screen.displayID)
        let size = screen.frame.size
        // The strips of the menu bar and the Dock, in points from the bottom of the screen.
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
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
            for window in windows {
                guard (window[kCGWindowLayer as String] as? Int) == 0 else { continue }
                layer0 += 1
                guard (window[kCGWindowSharingState as String] as? Int ?? 1) != 0,
                      (window[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                      let number = window[kCGWindowNumber as String] as? UInt32
                else { continue }
                let frame = (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
                var known: Known?
                if (window[kCGWindowAlpha as String] as? Double ?? 0) <= 0 {
                    hidden += 1
                } else if let frame, frame.width >= 40, frame.height >= 40 {
                    if !frame.intersects(display) {
                        offDisplay += 1
                        if debug {
                            let owner = window[kCGWindowOwnerName as String] as? String ?? "?"
                            let spaces = Spaces.spaces(ofWindow: Int(number)).map(String.init).joined(separator: ",")
                            offList.append("\(owner) at \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height)) on [\(spaces)]\(knownWindows[number] == nil ? "" : " remembered")")
                        }
                    } else {
                        let spaces = Spaces.spaces(ofWindow: Int(number))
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
                    remembered += 1
                }
                guard let known else { continue }
                fresh[number] = known
                for space in known.spaces where spaceIDs.contains(space) {
                    bySpace[space, default: []].append(Item(number: number, frame: known.frame, owner: known.owner))
                }
            }
            // Windows that are gone are forgotten.
            knownWindows = fresh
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
            for space in spaceIDs {
                guard let context = CGContext(
                    data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                ) else { continue }
                let bounds = CGRect(origin: .zero, size: size)
                if let wallpaper {
                    context.draw(wallpaper, in: bounds)
                } else {
                    context.setFillColor(CGColor(gray: 0.11, alpha: 1))
                    context.fill(bounds)
                }
                // Back to front.
                for item in (bySpace[space] ?? []).reversed() {
                    let image: CGImage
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
                    // Global top-left points to this context's bottom-left points.
                    let x = item.frame.minX - display.minX
                    let y = size.height - (item.frame.minY - display.minY) - item.frame.height
                    context.saveGState()
                    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.35))
                    context.draw(image, in: CGRect(x: x, y: y, width: item.frame.width, height: item.frame.height))
                    context.restoreGState()
                }
                if includesDock, let current {
                    // The menu bar and the Dock are the same on every Space: take them from the one on screen.
                    let scale = CGFloat(current.width) / size.width
                    let top = CGRect(x: 0, y: 0, width: CGFloat(current.width), height: menuBarHeight * scale)
                    let bottom = CGRect(x: 0, y: CGFloat(current.height) - dockStrip.height * scale,
                                        width: CGFloat(current.width), height: dockStrip.height * scale)
                    if menuBarHeight > 0, let strip = current.cropping(to: top) {
                        context.draw(strip, in: CGRect(x: 0, y: size.height - menuBarHeight, width: size.width, height: menuBarHeight))
                    }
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
                }
                completion(result, captured + missed.count)
            }
        }
    }
}
