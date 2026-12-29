import AppKit

/// The colour the M turns while Microsoft AutoUpdate is waiting. Gold unless the user picks another.
enum AlertColor: String, CaseIterable, Identifiable {
    case gold, teal, red

    var id: String { rawValue }

    var label: String {
        switch self {
        case .gold: "Gold"
        case .teal: "Teal"
        case .red: "Red"
        }
    }

    var color: NSColor {
        switch self {
        case .gold: NSColor(srgbRed: 0.93, green: 0.71, blue: 0.10, alpha: 1)
        case .teal: NSColor(srgbRed: 0.00, green: 0.64, blue: 0.65, alpha: 1)
        case .red: NSColor(srgbRed: 0.91, green: 0.20, blue: 0.17, alpha: 1)
        }
    }
}

/// Where the msupdate check of what is waiting has got to.
enum PendingCheck { case notRun, checking, done, failed }

/// Everything the M, its menu and its windows show: the user's settings, kept between launches,
/// and what Microsoft AutoUpdate is doing now.
@MainActor
final class AppState: ObservableObject {
    nonisolated static let countdownRange = 1...60
    static let defaultCountdownMinutes = 2
    /// With Auto-hide on, how long the M stays in the menu bar before it hides: after it was last
    /// needed, and after M363-Defer is started or opened again.
    static let autoHideDelay: TimeInterval = 180
    /// How many releases from the update history page are kept: the latest and the ones before it.
    static let shownReleaseCount = 4
    /// Details reads the update history page again when it opens if the copy is older than this.
    private static let releasesMaxAge: TimeInterval = 600

    private let defaults = UserDefaults.standard

    // MARK: - Callbacks

    /// Called after any change that alters the M or the windows.
    var onChange: (() -> Void)?
    /// Called when the user changes `quitsAutoUpdateOnLaunch`.
    var onQuitSettingChanged: (() -> Void)?
    /// Called with msupdate's answer, or nil when it gave none.
    var onPendingChecked: (([PendingUpdate]?) -> Void)?

    // MARK: - Settings

    @Published var autoHide: Bool {
        didSet { defaults.set(autoHide, forKey: DefaultsKey.autoHide); onChange?() }
    }
    @Published var alertColor: AlertColor {
        didSet { defaults.set(alertColor.rawValue, forKey: DefaultsKey.alertColor); onChange?() }
    }
    /// Quit AutoUpdate's window as soon as it opens, so it isn't in the app switcher or the Dock,
    /// rather than hiding it. On by default.
    @Published var quitsAutoUpdateOnLaunch: Bool {
        didSet {
            defaults.set(quitsAutoUpdateOnLaunch, forKey: DefaultsKey.quitsAutoUpdateOnLaunch)
            onQuitSettingChanged?()
        }
    }
    /// How long the Update now dialog counts down before it proceeds: 1 to 60 minutes. Defaults to 2.
    @Published var countdownMinutes: Int {
        didSet {
            let clamped = Self.clampCountdown(countdownMinutes)
            if clamped != countdownMinutes { countdownMinutes = clamped; return }
            defaults.set(countdownMinutes, forKey: DefaultsKey.countdownMinutes)
        }
    }

    static func clampCountdown(_ minutes: Int) -> Int {
        min(max(minutes, countdownRange.lowerBound), countdownRange.upperBound)
    }

    @Published var deferUntil: Date? {
        didSet {
            guard deferUntil != oldValue else { return }
            defaults.set(deferUntil, forKey: DefaultsKey.deferUntil)
            onChange?()
        }
    }

    // MARK: - AutoUpdate status

    /// Microsoft AutoUpdate's window app is open.
    @Published var isAutoUpdateRunning = false {
        didSet { if isAutoUpdateRunning != oldValue { onChange?() } }
    }
    /// AutoUpdate is the user's: they chose Show, or it offers only updates they have already been
    /// shown. It is not hidden.
    @Published var isShownByUser = false {
        didSet { if isShownByUser != oldValue { onChange?() } }
    }
    /// Update now is running: AutoUpdate is never hidden, so its prompts can be seen.
    @Published var isUpdating = false {
        didSet { if isUpdating != oldValue { onChange?() } }
    }
    /// msupdate last said updates are waiting on this Mac, whether or not AutoUpdate's window is open.
    @Published var hasUpdatesWaiting = false {
        didSet { if hasUpdatesWaiting != oldValue { onChange?() } }
    }

    /// What msupdate says is waiting on this Mac.
    @Published private(set) var pending: [PendingUpdate] = []
    @Published private(set) var pendingCheck: PendingCheck = .notRun
    /// The msupdate check under way, if any.
    private var pendingTask: Task<[PendingUpdate]?, Never>?

    // MARK: - Releases

    /// The latest release on Microsoft's update history page and the 3 before it.
    @Published private(set) var releases: [Release] {
        didSet {
            if let data = try? JSONEncoder().encode(releases) { defaults.set(data, forKey: DefaultsKey.releases) }
        }
    }
    @Published private(set) var releasesFailed = false
    private var releasesFetchedAt: Date?
    /// The newest release already on record when AutoUpdate appeared.
    private var versionOnRecordAtAlert: String?

    // MARK: - Install dates

    /// When each release (by version) was installed on this Mac, kept so a release still shows its
    /// date once a newer one replaces it.
    @Published private(set) var installedDates: [String: Date] {
        didSet {
            defaults.set(installedDates.mapValues { $0.timeIntervalSince1970 }, forKey: DefaultsKey.installedDates)
        }
    }
    /// The Office build on this Mac now ("16.115.26112915") and when this Mac installed it.
    @Published private(set) var currentBuild: String?
    @Published private(set) var currentBuildInstalled: Date?
    /// The builds of Word, Excel, PowerPoint, Outlook and OneNote when the date above was read, so it is
    /// read again when any of them changes: an app updated later, by Update now or by the user.
    private var currentSignature: String?

    let isFirstLaunch: Bool

    init() {
        defaults.register(defaults: [
            DefaultsKey.autoHide: false,
            DefaultsKey.alertColor: AlertColor.gold.rawValue,
            DefaultsKey.countdownMinutes: Self.defaultCountdownMinutes,
            DefaultsKey.quitsAutoUpdateOnLaunch: true,
        ])
        quitsAutoUpdateOnLaunch = defaults.bool(forKey: DefaultsKey.quitsAutoUpdateOnLaunch)
        countdownMinutes = Self.clampCountdown(defaults.integer(forKey: DefaultsKey.countdownMinutes))
        autoHide = defaults.bool(forKey: DefaultsKey.autoHide)
        alertColor = AlertColor(rawValue: defaults.string(forKey: DefaultsKey.alertColor) ?? "") ?? .gold
        deferUntil = defaults.object(forKey: DefaultsKey.deferUntil) as? Date
        releases = defaults.data(forKey: DefaultsKey.releases)
            .flatMap { try? JSONDecoder().decode([Release].self, from: $0) } ?? []
        installedDates = (defaults.dictionary(forKey: DefaultsKey.installedDates) as? [String: Double] ?? [:])
            .mapValues { Date(timeIntervalSince1970: $0) }
        isFirstLaunch = !defaults.bool(forKey: DefaultsKey.launchedBefore)
        defaults.set(true, forKey: DefaultsKey.launchedBefore)
    }

    var isDeferred: Bool {
        guard let deferUntil else { return false }
        return deferUntil > Date()
    }

    /// Updates are waiting (or AutoUpdate is open) and not deferred: the M shows in the alert colour.
    var isAlertActive: Bool { (isAutoUpdateRunning || hasUpdatesWaiting) && !isDeferred }

    /// What AutoUpdate is about to update. From msupdate when it answered; if it found nothing but
    /// AutoUpdate itself, that is AutoUpdate updating itself. If msupdate could not be asked, the
    /// update history page decides: no release newer than the ones on record means AutoUpdate.
    var waitingProducts: [String] {
        if pendingCheck == .done {
            let others = pending.filter { $0.id != MSUpdate.autoUpdateID }
            return others.isEmpty ? ["AutoUpdate"] : pending.map(\.label)
        }
        guard let latest = releases.first, latest.version != versionOnRecordAtAlert else { return ["AutoUpdate"] }
        return latest.products
    }

    func alertBegan() {
        versionOnRecordAtAlert = releases.first?.version
        Task { await refreshReleases(force: true) }
        Task { await checkPending() }
    }

    // MARK: - Install dates

    /// When a release was installed on this Mac, as recorded by recordInstalledDates.
    func installedDate(of release: Release) -> Date? {
        installedDates[release.version]
    }

    /// The Installed date under Latest: when this
    /// Mac installed the Office update it has now, even one Microsoft's page doesn't list yet. Blank
    /// until this Mac has installed the latest release on the page.
    func latestInstalledDate() -> Date? {
        guard let latest = releases.first else { return nil }
        if let current = currentBuild, let listed = latest.build,
           current.compare(listed, options: .numeric) == .orderedDescending {
            return currentBuildInstalled
        }
        return installedDate(of: latest)
    }

    /// Records the install date of each release on record not yet recorded, and of the build on this
    /// Mac now: from macOS's install record, or from the apps if it is the build installed now.
    func recordInstalledDates() async {
        let current = OfficeApp.currentBuild
        let signature = OfficeApp.buildSignature
        let needCurrent = current != nil && (signature != currentSignature || currentBuildInstalled == nil)
        let missing = releases.filter { installedDates[$0.version] == nil }
        var builds = missing.compactMap(\.build)
        if needCurrent, let current { builds.append(current) }
        guard !builds.isEmpty else { return }
        let fromLog = await Task.detached { InstallLog.dates(ofBuilds: builds) }.value
        if needCurrent, let current {
            currentBuild = current
            currentSignature = signature
            currentBuildInstalled = fromLog[current] ?? OfficeApp.installedDate(ofBuild: current)
            if let date = currentBuildInstalled {
                logger.notice(
                    "This Mac has \(current, privacy: .public), installed \(date.formatted(), privacy: .public)")
            }
        }
        for release in missing {
            guard let date = release.build.flatMap({ fromLog[$0] })
                    ?? OfficeApp.installedDate(ofRelease: release.version) else { continue }
            installedDates[release.version] = date
            logger.notice("Installed \(release.version, privacy: .public): \(date.formatted(), privacy: .public)")
        }
    }

    // MARK: - Releases

    func refreshReleases(force: Bool = false) async {
        // Read again when Details opens if it is more than 10 minutes old.
        if !force, let fetchedAt = releasesFetchedAt, Date().timeIntervalSince(fetchedAt) < Self.releasesMaxAge {
            await recordInstalledDates()
            return
        }
        do {
            let fetched = try await ReleaseHistory.fetch()
            releases = Array(fetched.prefix(Self.shownReleaseCount))
            releasesFailed = false
            releasesFetchedAt = Date()
            await recordInstalledDates()
        } catch {
            releasesFailed = true
            await recordInstalledDates()
            logger.error("Update history page: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - What is waiting

    /// Asks msupdate what is waiting. Returns its answer, or nil if it gave none. Only one check runs
    /// at a time: a caller arriving during one gets that check's answer.
    @discardableResult
    func checkPending() async -> [PendingUpdate]? {
        if let pendingTask { return await pendingTask.value }
        let task = Task { await runPendingCheck() }
        pendingTask = task
        let result = await task.value
        pendingTask = nil
        return result
    }

    private func runPendingCheck() async -> [PendingUpdate]? {
        pendingCheck = .checking
        let result = await MSUpdate.list()
        pending = result ?? []
        pendingCheck = result == nil ? .failed : .done
        if let result { hasUpdatesWaiting = !result.isEmpty }
        let answer = result.map { $0.map(\.label).joined(separator: ", ") } ?? "no answer"
        logger.info("msupdate: \(answer, privacy: .public)")
        onPendingChecked?(result)
        return result
    }
}
