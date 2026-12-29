import AppKit
import MachO

/// The ordered spaces of one display.
struct SpaceLayout {
    let displayUUID: String
    let spaceIDs: [UInt64]
    var currentIndex: Int
    let screen: NSScreen

    var displayID: CGDirectDisplayID { screen.displayID }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    static var underCursor: NSScreen? {
        let location = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(location, $0.frame, false) } ?? main ?? screens.first
    }
}

/// Read-only access to the space list through private CoreGraphics services.
enum Spaces {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32, CFString?) -> Unmanaged<CFArray>?

    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

    private static let mainConnection: MainConnectionFn? = {
        guard let pointer = dlsym(rtldDefault, "CGSMainConnectionID") else { return nil }
        return unsafeBitCast(pointer, to: MainConnectionFn.self)
    }()

    private typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let copySpacesForWindows: CopySpacesForWindowsFn? = {
        guard let pointer = dlsym(rtldDefault, "CGSCopySpacesForWindows") else { return nil }
        return unsafeBitCast(pointer, to: CopySpacesForWindowsFn.self)
    }()

    // MARK: - Switch without the Dock

    private typealias PerformFn = @convention(c) (AnyObject) -> Void
    private typealias AllocFn = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
    private typealias InitSpacesFn = @convention(c) (AnyObject, Selector, NSArray) -> Unmanaged<AnyObject>?
    private typealias InitCurrentFn = @convention(c) (AnyObject, Selector, NSString, UInt64) -> Unmanaged<AnyObject>?

    private static let skyLightPath = "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight"

    /// The function the Dock's bridge uses to send a space operation to WindowServer. It is in SkyLight's symbol
    /// table but not exported, so dlsym cannot find it.
    private static let performBridged: PerformFn? = {
        dlopen(skyLightPath, RTLD_NOW)
        // Without WindowManagement the bridge has no manager and drops every operation without an error.
        dlopen("/System/Library/PrivateFrameworks/WindowManagement.framework/Versions/A/WindowManagement", RTLD_NOW)
        guard NSClassFromString("WMClientWindowManager") != nil,
              let pointer = localSymbol("__ZL54SLSPerformAsynchronousBridgedWindowManagementOperationP47SLSAsynchronousBridgedWindowManagementOperation")
        else { return nil }
        return unsafeBitCast(pointer, to: PerformFn.self)
    }()

    private static func localSymbol(_ name: String) -> UnsafeRawPointer? {
        for i in 0..<_dyld_image_count() {
            guard let imageName = _dyld_get_image_name(i), String(cString: imageName) == skyLightPath,
                  let header = _dyld_get_image_header(i)
            else { continue }
            let slide = _dyld_get_image_vmaddr_slide(i)
            var linkedit: UnsafePointer<segment_command_64>?
            var symtab: UnsafePointer<symtab_command>?
            var command = UnsafeRawPointer(header).advanced(by: MemoryLayout<mach_header_64>.size)
            for _ in 0..<header.pointee.ncmds {
                let load = command.assumingMemoryBound(to: load_command.self).pointee
                if load.cmd == LC_SEGMENT_64 {
                    let segment = command.assumingMemoryBound(to: segment_command_64.self)
                    if withUnsafeBytes(of: segment.pointee.segname, { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) == SEG_LINKEDIT {
                        linkedit = segment
                    }
                } else if load.cmd == LC_SYMTAB {
                    symtab = command.assumingMemoryBound(to: symtab_command.self)
                }
                command = command.advanced(by: Int(load.cmdsize))
            }
            guard let linkedit, let symtab else { return nil }
            let base = UInt(bitPattern: slide) &+ UInt(linkedit.pointee.vmaddr) &- UInt(linkedit.pointee.fileoff)
            guard let symbols = UnsafePointer<nlist_64>(bitPattern: base &+ UInt(symtab.pointee.symoff)),
                  let strings = UnsafePointer<CChar>(bitPattern: base &+ UInt(symtab.pointee.stroff))
            else { return nil }
            for index in 0..<Int(symtab.pointee.nsyms) {
                let symbol = symbols[index]
                guard symbol.n_value != 0, strcmp(strings + Int(symbol.n_un.n_strx), name) == 0 else { continue }
                return UnsafeRawPointer(bitPattern: UInt(symbol.n_value) &+ UInt(bitPattern: slide))
            }
            return nil
        }
        return nil
    }

    private static func operation(_ className: String) -> (AnyClass, AnyObject)? {
        let alloc = NSSelectorFromString("alloc")
        guard let cls = NSClassFromString(className), let method = class_getClassMethod(cls, alloc) else { return nil }
        // `init` takes over this reference.
        let object = unsafeBitCast(method_getImplementation(method), to: AllocFn.self)(cls, alloc).takeUnretainedValue()
        return (cls, object)
    }

    private static func spacesOperation(_ className: String, _ spaces: [UInt64]) -> AnyObject? {
        let selector = NSSelectorFromString("initWithSpaces:")
        guard let (cls, object) = operation(className), let imp = class_getMethodImplementation(cls, selector) else { return nil }
        return unsafeBitCast(imp, to: InitSpacesFn.self)(object, selector, spaces.map { NSNumber(value: $0) } as NSArray)?.takeRetainedValue()
    }

    /// Set when a switch did not happen: from macOS 27.3 on, WindowManager rejects these operations from other apps,
    /// with no error to the caller ("Rejecting bridged window management operation" in the system log).
    static var switchWithoutDockRefused = false

    static var canSwitchWithoutDock: Bool { performBridged != nil && !switchWithoutDockRefused }

    /// Makes `to` the current space of a display at once, with no Dock and no slide, in the order the Dock uses:
    /// show the new space, make it current, hide the old one.
    static func switchWithoutDock(display: String, from: UInt64, to: UInt64) -> Bool {
        guard let performBridged,
              let show = spacesOperation("SLSBridgedShowSpacesOperation", [to]),
              let hide = spacesOperation("SLSBridgedHideSpacesOperation", [from])
        else { return false }
        let selector = NSSelectorFromString("initWithDisplayIdentifier:spaceID:")
        guard let (cls, object) = operation("SLSBridgedManagedDisplaySetCurrentSpaceOperation"),
              let imp = class_getMethodImplementation(cls, selector),
              let setCurrent = unsafeBitCast(imp, to: InitCurrentFn.self)(object, selector, display as NSString, to)?.takeRetainedValue()
        else { return false }
        performBridged(show)
        performBridged(setCurrent)
        performBridged(hide)
        return true
    }

    /// The spaces a window is on. Empty when unknown, or when the window was never on screen.
    static func spaces(ofWindow windowNumber: Int) -> [UInt64] {
        guard windowNumber > 0, let mainConnection, let copySpacesForWindows else { return [] }
        let allSpaces: Int32 = 7
        let windows = [NSNumber(value: windowNumber)] as CFArray
        let spaces = copySpacesForWindows(mainConnection(), allSpaces, windows)?.takeRetainedValue() as? [NSNumber]
        return spaces?.map { $0.uint64Value } ?? []
    }

    /// For each space, the names of the apps with a big window on it (at least `minCoverage` of the display),
    /// front first, each name once, with the app's process. Only windows on `displayID` count.
    static func bigAppNames(on displayID: CGDirectDisplayID, minCoverage: CGFloat = 0.4) -> [UInt64: [(name: String, pid: pid_t)]] {
        let display = CGDisplayBounds(displayID)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [:] }
        var names: [UInt64: [(name: String, pid: pid_t)]] = [:]
        for window in windows {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  (window[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let name = window[kCGWindowOwnerName as String] as? String,
                  let number = window[kCGWindowNumber as String] as? Int,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else { continue }
            let shared = bounds.intersection(display)
            guard !shared.isNull, shared.width * shared.height >= minCoverage * display.width * display.height else { continue }
            for space in spaces(ofWindow: number) where !(names[space]?.contains { $0.name == name } ?? false) {
                names[space, default: []].append((name, pid))
            }
        }
        return names
    }

    private static let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFn? = {
        guard let pointer = dlsym(rtldDefault, "CGSCopyManagedDisplaySpaces") else { return nil }
        return unsafeBitCast(pointer, to: CopyManagedDisplaySpacesFn.self)
    }()

    static var isAvailable: Bool {
        mainConnection != nil && copyManagedDisplaySpaces != nil
    }

    static func layout(for screen: NSScreen) -> SpaceLayout? {
        guard let mainConnection, let copyManagedDisplaySpaces else { return nil }
        let connection = mainConnection()
        guard connection != 0,
              let displays = copyManagedDisplaySpaces(connection, nil)?.takeRetainedValue() as? [[String: Any]],
              !displays.isEmpty
        else { return nil }

        let uuid = displayUUID(for: screen)
        // With "Displays have separate Spaces" off there is one entry, named "Main".
        let entry = displays.first { ($0["Display Identifier"] as? String) == uuid } ?? displays[0]

        guard let spaces = entry["Spaces"] as? [[String: Any]] else { return nil }
        let ids = spaces.compactMap { ($0["id64"] as? NSNumber)?.uint64Value }
        guard !ids.isEmpty,
              let current = ((entry["Current Space"] as? [String: Any])?["id64"] as? NSNumber)?.uint64Value,
              let index = ids.firstIndex(of: current)
        else { return nil }

        return SpaceLayout(
            displayUUID: (entry["Display Identifier"] as? String) ?? uuid ?? "Main",
            spaceIDs: ids,
            currentIndex: index,
            screen: screen
        )
    }

    private static func displayUUID(for screen: NSScreen) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(screen.displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}
