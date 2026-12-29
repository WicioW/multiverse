import Foundation
import os

/// Turns the macOS swipe between Spaces off for the length of our own gesture, with no permission: the setting the
/// Dock reads for it is a plain preference, and the Dock reads it again when System Settings posts these notices.
/// The user's values are saved before the change, so a launch after a crash puts them back.
final class SystemSwipe {
    private static let names = [
        "com.apple.trackpad.threeFingerHorizSwipeGesture": "3FHorizSwipeDidChangeNotification",
        "com.apple.trackpad.fourFingerHorizSwipeGesture": "4FHorizSwipeDidChangeNotification",
    ]
    private static let savedKey = "savedSystemSwipe"

    private static let trackpadKeys = ["threeFingerHorizSwipe", "fourFingerHorizSwipe"]

    /// True while the trackpad itself reports no swipes. Until then the Dock drops a jump that comes before the
    /// fingers lift. Main thread only.
    private(set) static var trackpadIsQuiet = false
    private static var turn = 0

    /// What System Settings itself uses to set the trackpad, about 20 ms for both values. A private class: without
    /// it only the Dock's setting changes, and every jump waits for the release.
    private lazy var trackpad: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/PreferencePanesSupport.framework/PreferencePanesSupport", RTLD_NOW) != nil,
              let type = NSClassFromString("MTTGestureBackEnd") as? NSObject.Type,
              type.responds(to: NSSelectorFromString("sharedInstance")),
              let shared = type.perform(NSSelectorFromString("sharedInstance"))?.takeUnretainedValue() as? NSObject,
              Self.trackpadKeys.allSatisfy({
                  shared.responds(to: NSSelectorFromString($0))
                      && shared.responds(to: NSSelectorFromString("set" + $0.prefix(1).uppercased() + $0.dropFirst() + ":"))
              })
        else {
            log.error("no access to the trackpad settings")
            return nil
        }
        return shared
    }()

    private let defaults: UserDefaults
    private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "swipe")
    /// Holds and restores run here one after another, so the last one always wins.
    private let queue = DispatchQueue(label: "io.github.wiciow.multiverse.swipe", qos: .userInteractive)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        queue.async { [weak self] in _ = self?.trackpad }
    }

    func hold() {
        Self.turn += 1
        let turn = Self.turn
        queue.async { [self] in
            // Values still saved are the user's: a second save would take our zeros for them.
            guard defaults.dictionary(forKey: Self.savedKey) == nil else { return }
            let started = Date()
            // A missing value is left out here, and removed again by `restore`.
            var saved = Self.names.keys.reduce(into: [String: Int]()) { $0[$1] = Self.read($1) }
            for key in Self.trackpadKeys { saved[key] = trackpad?.value(forKey: key) as? Int }
            defaults.set(saved, forKey: Self.savedKey)
            defaults.synchronize()
            Self.write(Self.names.mapValues { _ in 0 })
            let dock = Int(Date().timeIntervalSince(started) * 1000)
            guard let trackpad else { return }
            for key in Self.trackpadKeys { trackpad.setValue(0, forKey: key) }
            log.notice("macOS swipe off in \(dock) ms, in the trackpad in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
            // The trackpad takes the new value a moment after the call.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if turn == Self.turn { Self.trackpadIsQuiet = true }
            }
        }
    }

    /// Does nothing when no values are saved. `now` waits for the end, for a quit.
    func restore(now: Bool = false) {
        Self.turn += 1
        Self.trackpadIsQuiet = false
        queue.async { [self] in
            guard let saved = defaults.dictionary(forKey: Self.savedKey) as? [String: Int] else { return }
            for key in Self.trackpadKeys { if let value = saved[key] { trackpad?.setValue(value, forKey: key) } }
            // After the trackpad, which writes these keys too.
            let synced = Self.write(saved)
            guard synced else { return log.error("macOS swipe not restored: the next gesture or launch tries again") }
            defaults.removeObject(forKey: Self.savedKey)
            defaults.synchronize()
            log.notice("macOS swipe back: \(saved.description, privacy: .public)")
        }
        if now { queue.sync {} }
    }

    private static func read(_ key: String) -> Int? {
        CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? Int
    }

    /// Sets both keys; a key that `values` does not have is removed.
    @discardableResult
    private static func write(_ values: [String: Int]) -> Bool {
        for key in names.keys {
            CFPreferencesSetValue(key as CFString, values[key] as CFNumber?, kCFPreferencesAnyApplication,
                                  kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
        let synced = CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        for name in names.values {
            DistributedNotificationCenter.default().postNotificationName(.init(name), object: nil, userInfo: nil, deliverImmediately: true)
        }
        return synced
    }
}
