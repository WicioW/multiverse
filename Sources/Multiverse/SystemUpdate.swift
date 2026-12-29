import Foundation

/// Remembers when macOS was updated under the installed Multiverse. A new macOS can break the switch between Spaces
/// (27.3 did), so a newer Multiverse is then worth a window, and worth looking for more often.
struct SystemUpdate {
    private static let systemKey = "lastMacOS"
    private static let dateKey = "macOSUpdatedAt"
    /// The Multiverse that was installed then: a later one does not count as older than this macOS.
    private static let appKey = "macOSUpdatedUnder"
    private static let offeredKey = "macOSUpdateOffered"

    var defaults = UserDefaults.standard
    var app = UpdateInstaller.currentVersion
    var system = SystemUpdate.currentSystem

    static var currentSystem: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)" + (version.patchVersion > 0 ? ".\(version.patchVersion)" : "")
    }

    /// At launch. The first launch only remembers the version.
    func note(now: Date = Date()) {
        if let last = defaults.string(forKey: Self.systemKey), UpdateInstaller.isNewer(system, than: last) {
            defaults.set(now, forKey: Self.dateKey)
            defaults.set(app, forKey: Self.appKey)
        }
        defaults.set(system, forKey: Self.systemKey)
    }

    /// macOS is newer than this copy of Multiverse, as far as the launches show.
    private var isAhead: Bool { defaults.string(forKey: Self.appKey) == app }

    /// Each hour in the week after a macOS update, else once a day.
    func checkInterval(now: Date = Date()) -> TimeInterval {
        guard isAhead, let date = defaults.object(forKey: Self.dateKey) as? Date, now.timeIntervalSince(date) < 7 * 24 * 3600
        else { return 24 * 3600 }
        return 3600
    }

    /// True once for each release on each macOS.
    func shouldOffer(_ release: String) -> Bool {
        let offer = "\(system) \(release)"
        guard isAhead, defaults.string(forKey: Self.offeredKey) != offer else { return false }
        defaults.set(offer, forKey: Self.offeredKey)
        return true
    }
}
