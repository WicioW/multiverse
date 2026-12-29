import AppKit
import os
import Security

private let log = Logger(subsystem: "io.github.wiciow.multiverse", category: "update")

/// A release on GitHub.
struct Release {
    let version: String
    let dmg: URL
    let page: URL
    /// The download is the one signed with Developer ID.
    let isDeveloperID: Bool
}

enum UpdateError: Error {
    /// GitHub gave no answer, or one that is not a release.
    case noAnswer(String)
    /// The release has no `Multiverse.dmg`.
    case noDownload
    /// The app in the download does not have the signature of a release, or is not newer than this one.
    case notVerified
    /// The app is in a place that cannot be written to.
    case cannotReplace(String)
}

/// The steps of an update that show nothing. `Updater` calls them and talks to the user.
enum UpdateInstaller {
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/WicioW/multiverse/releases/latest")!
    /// The notarized download. Each release also has "Multiverse.dmg", signed with the old certificate:
    /// the updaters of 0.1.15 and before download only that name and trust only that certificate.
    private static let downloadName = "Multiverse-Installer.dmg"
    private static let legacyDownloadName = "Multiverse.dmg"

    /// The signatures of a release, as scripts/release.sh makes them and checks them against these lines.
    /// A download is installed only if it has one of them. So a release that someone else put on GitHub is
    /// refused, and a copy that was built from source (it has its own identity) does not replace itself
    /// with a release. Legacy: the self-signed certificate of the releases before Developer ID.
    private static let legacyRequirementText = #"identifier "io.github.wiciow.multiverse" and certificate leaf = H"b448bef11f87cfded648c1ae65bed05cf087975c""#
    private static let developerIDRequirementText = #"identifier "io.github.wiciow.multiverse" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "45NC5FBF8J""#

    private static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        SecRequirementCreateWithString(text as CFString, [], &requirement)
        return requirement
    }
    private static let releaseRequirement = requirement("(\(legacyRequirementText)) or (\(developerIDRequirementText))")
    private static let developerIDRequirement = requirement(developerIDRequirementText)

    /// Set by a copy with the old signature just before it installs one signed with Developer ID. macOS then
    /// asks for the permissions again, and the new copy says why at its first launch.
    static let movedToDeveloperIDKey = "movedToDeveloperID"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// True when this running copy is a release, and not a copy that was built from source.
    static let isReleaseBuild = runningCopySatisfies(releaseRequirement)
    /// True when this running copy has the old signature: it moves to the Developer ID copy of its own version.
    static let isLegacySigned = runningCopySatisfies(requirement(legacyRequirementText))
    /// True when this running copy is signed with Developer ID.
    static let isDeveloperIDSigned = runningCopySatisfies(developerIDRequirement)

    private static func runningCopySatisfies(_ requirement: SecRequirement?) -> Bool {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, let requirement else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    /// True when `release` should be offered: a newer one, or the Developer ID copy of this version
    /// while this copy has the old signature.
    static func offers(_ release: Release) -> Bool {
        isNewer(release.version, than: currentVersion)
            || (isLegacySigned && release.isDeveloperID && release.version == currentVersion)
    }

    static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    /// The newest release. `nil` when the project has no release.
    static func latestRelease() async throws -> Release? {
        struct Answer: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let html_url: URL
            let assets: [Asset]
        }

        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw UpdateError.noAnswer(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw UpdateError.noAnswer("GitHub answered with status \(status).")
        }
        // Releases from before Developer ID have only the legacy name.
        guard let asset = answer.assets.first(where: { $0.name == downloadName })
                ?? answer.assets.first(where: { $0.name == legacyDownloadName }),
              asset.browser_download_url.scheme == "https", asset.browser_download_url.host == "github.com"
        else { throw UpdateError.noDownload }

        let tag = answer.tag_name
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, dmg: asset.browser_download_url, page: answer.html_url,
                       isDeveloperID: asset.name == downloadName)
    }

    /// Downloads the disk image of `release` into a new folder that only this user can read.
    /// The caller deletes the folder of the file.
    static func download(_ release: Release) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("multiverse-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let (file, response) = try await session.download(from: release.dmg)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError.noAnswer("The download did not start.")
            }
            let dmg = folder.appendingPathComponent(downloadName)
            try FileManager.default.moveItem(at: file, to: dmg)
            return dmg
        } catch let error as UpdateError {
            try? FileManager.default.removeItem(at: folder)
            throw error
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw UpdateError.noAnswer(error.localizedDescription)
        }
    }

    /// Puts the app from `dmg` in the place of `target`. Before that, the copy that will be installed
    /// must have the signature of a release and a version that is newer than `current`.
    /// It blocks, so do not call it on the main thread.
    static func install(dmg: URL, over target: URL, newerThan current: String) throws {
        let files = FileManager.default
        let mount = dmg.deletingLastPathComponent().appendingPathComponent("mount")
        do {
            try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
        } catch {
            throw UpdateError.notVerified
        }
        defer { try? run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }

        let source = mount.appendingPathComponent(target.lastPathComponent)
        let values = try? source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isDirectory == true, values?.isSymbolicLink != true else { throw UpdateError.notVerified }

        // A folder on the volume of the app, so the last step is a rename and not a copy.
        let staging: URL
        do {
            staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        } catch {
            throw UpdateError.cannotReplace(error.localizedDescription)
        }
        defer { try? files.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(target.lastPathComponent)
        do {
            try files.copyItem(at: source, to: staged)
        } catch {
            throw UpdateError.cannotReplace(error.localizedDescription)
        }

        // The copy is examined, not the disk image: it is the copy that will run.
        guard isRelease(staged) else {
            log.error("the download does not have the signature of a release")
            throw UpdateError.notVerified
        }
        let movesToDeveloperID = isLegacySigned && satisfies(staged, developerIDRequirement)
        let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
        guard let version = info?["CFBundleShortVersionString"] as? String,
              isNewer(version, than: current) || (movesToDeveloperID && version == current)
        else {
            log.error("the download is not newer than this app")
            throw UpdateError.notVerified
        }
        if movesToDeveloperID {
            UserDefaults.standard.set(true, forKey: movedToDeveloperIDKey)
        }

        do {
            _ = try files.replaceItemAt(target, withItemAt: staged)
        } catch {
            throw UpdateError.cannotReplace(error.localizedDescription)
        }
        log.notice("installed \(version, privacy: .public)")
    }

    /// True when the app at `url` is complete, not changed, and has the signature of a release.
    static func isRelease(_ url: URL) -> Bool {
        satisfies(url, releaseRequirement)
    }

    private static func satisfies(_ url: URL, _ requirement: SecRequirement?) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code, let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
    }
}

/// Looks for a new release at launch and once a day, without a window. When there is one, the menu
/// offers "Install Update X". After an update of macOS it looks each hour for a week, and a window offers the release.
/// "Check for Updates…" in the menu asks GitHub at once and says the result.
/// All of it runs on the main thread.
final class Updater {
    private enum Activity {
        case idle, checking, downloading, installing
    }

    private static let releasesPage = URL(string: "https://github.com/WicioW/multiverse/releases/latest")!

    private var activity = Activity.idle
    private var timer: Timer?
    /// A newer release found by the check in the background.
    private(set) var available: Release? {
        didSet { availableChanged?() }
    }
    /// Called when an update is found, so the menu bar icon can show it.
    var availableChanged: (() -> Void)?
    /// Opens the app again. After an install, the app that opens is the new one.
    var relaunch: (() -> Void)?

    var isBusy: Bool {
        activity != .idle
    }

    var menuTitle: String {
        switch activity {
        case .idle: return available.map { "Install Update \($0.version)" } ?? "Check for Updates…"
        case .checking: return "Checking for Updates…"
        case .downloading: return "Downloading Update…"
        case .installing: return "Installing Update…"
        }
    }

    private let systemUpdate = SystemUpdate()

    /// Checks now in the background, then again and again.
    func startChecking() {
        systemUpdate.note()
        checkAndRepeat()
    }

    private func checkAndRepeat() {
        checkQuietly()
        let interval = systemUpdate.checkInterval()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.checkAndRepeat() }
        timer.tolerance = interval / 24
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func checkQuietly() {
        guard !isBusy else { return }
        Task { @MainActor in
            guard let release = try? await UpdateInstaller.latestRelease(),
                  UpdateInstaller.offers(release)
            else { return }
            available = release
            log.notice("update available: \(release.version, privacy: .public)")
            // A window in the middle of a gesture would end it.
            while GestureActivity.shared.busy { try? await Task.sleep(for: .seconds(1)) }
            guard !isBusy, systemUpdate.shouldOffer(release.version) else { return }
            log.notice("macOS was updated: offering \(release.version, privacy: .public) in a window")
            SystemUpdateWindow.show(system: systemUpdate.system, current: systemUpdate.app, new: release.version) {
                self.menuAction()
            }
        }
    }

    /// The menu item: installs the update found in the background, or checks now.
    func menuAction() {
        guard !isBusy else { return }
        SystemUpdateWindow.dismiss()
        if let available {
            install(available)
        } else {
            check()
        }
    }

    private func check() {
        activity = .checking
        Task { @MainActor in
            let current = UpdateInstaller.currentVersion
            let release: Release?
            do {
                release = try await UpdateInstaller.latestRelease()
            } catch {
                activity = .idle
                show(error, page: nil)
                return
            }
            activity = .idle
            guard let release, UpdateInstaller.offers(release) else {
                inform("Multiverse is up to date", "Version \(current) is the newest version.")
                return
            }
            available = release
            let text = release.version == current
                ? "This version is now signed by Apple. Multiverse downloads it, installs it, and opens again. "
                    + "macOS then asks once more for its permissions."
                : "You have version \(current). Multiverse downloads the update, installs it, and opens again."
            guard ask(
                "Multiverse \(release.version) is available", text,
                confirm: "Install Update", cancel: "Not Now"
            ) else { return }
            install(release)
        }
    }

    private func install(_ release: Release) {
        guard UpdateInstaller.isReleaseBuild else {
            // Built from source: it has the signature of this Mac, so a release cannot take its place
            // without its permissions being lost. Build the new version from source instead.
            if ask(
                "Multiverse \(release.version) is available",
                "This copy was built from source. Download the new version, or build it from the source again.",
                confirm: "Open Download Page", cancel: "Not Now"
            ) {
                NSWorkspace.shared.open(release.page)
            }
            return
        }
        // The app is replaced where it is. A copy that runs from the disk image or from a folder
        // that macOS keeps read-only cannot be replaced.
        let target = Bundle.main.bundleURL
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            show(UpdateError.cannotReplace("Move Multiverse to the Applications folder, open it from there, and try again."), page: release.page)
            return
        }
        let current = UpdateInstaller.currentVersion
        Task { @MainActor in
            defer { activity = .idle }
            do {
                activity = .downloading
                let dmg = try await UpdateInstaller.download(release)
                defer { try? FileManager.default.removeItem(at: dmg.deletingLastPathComponent()) }
                activity = .installing
                try await Task.detached(priority: .userInitiated) {
                    try UpdateInstaller.install(dmg: dmg, over: target, newerThan: current)
                }.value
            } catch {
                show(error, page: release.page)
                return
            }
            relaunch?()
        }
    }

    private func show(_ error: Error, page: URL?) {
        log.error("\(String(describing: error), privacy: .public)")
        let title: String
        let text: String
        switch error {
        case UpdateError.noAnswer(let reason):
            title = "Multiverse couldn’t check for updates"
            text = reason
        case UpdateError.noDownload:
            title = "Multiverse couldn’t check for updates"
            text = "The newest release has no download for this app."
        case UpdateError.notVerified:
            title = "The update was not installed"
            text = "The download is not a release of Multiverse that this app can trust. Nothing was changed."
        case UpdateError.cannotReplace(let reason):
            title = "The update was not installed"
            text = reason
        default:
            title = "The update was not installed"
            text = error.localizedDescription
        }
        if ask(title, text, confirm: "Open Download Page", cancel: "OK") {
            NSWorkspace.shared.open(page ?? Self.releasesPage)
        }
    }

    private func inform(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func ask(_ title: String, _ text: String, confirm: String, cancel: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
