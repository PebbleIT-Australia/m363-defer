import AppKit

/// Watches for Microsoft AutoUpdate's window app opening and keeps it hidden until the user
/// chooses Show. Once they have, AutoUpdate is theirs: it is hidden again only when it offers an
/// update they have not been shown.
@MainActor
final class AutoUpdateWatcher {
    nonisolated static let bundleID = "com.microsoft.autoupdate2"
    /// How many shown updates are remembered.
    private static let shownVersionsKept = 100
    /// How long after Show opens AutoUpdate its launch still counts as opened by Show.
    private static let showLaunchWindow: TimeInterval = 60
    /// The pauses, in seconds, between hides while AutoUpdate finishes opening.
    private static let hideSchedule: [Double] = [0.0, 0.1, 0.2, 0.3, 0.5, 1, 2, 3]
    /// The pauses, in seconds, between quits while AutoUpdate finishes opening: about 10 seconds in all.
    private static let quitSchedule: [Double] = [0.0, 0.2, 0.3, 0.5, 1, 2, 3, 3]

    private let state: AppState
    private let defaults = UserDefaults.standard
    private var observers: [NSObjectProtocol] = []
    private var autoUpdateApp: NSRunningApplication?
    /// The app the user was last using, which gets the keyboard back when AutoUpdate is hidden.
    private var lastOtherApp: NSRunningApplication? = {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != AutoUpdateWatcher.bundleID,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        return front
    }()
    /// AutoUpdate opened while versions were on record as shown: it stays visible until msupdate
    /// says whether it offers anything new.
    private var isAwaitingCheck = false
    /// AutoUpdate was quit as it opened, and msupdate hasn't yet said what it was offering.
    private var wasQuitUnchecked = false
    /// msupdate gave no answer about an AutoUpdate that was quit, so updates are taken to be waiting:
    /// AutoUpdate opens its window when they are, and quitting it silently would leave the user
    /// never knowing.
    private var isAssumedWaiting = false
    /// Until when the next AutoUpdate launch counts as opened by Show.
    private var showNextLaunchUntil: Date?
    /// The Update now countdown is on screen: AutoUpdate is hidden rather than quit meanwhile.
    var isCountdownShowing = false
    /// AutoUpdate is being quit by `quitQuietly`.
    private var isQuitting = false
    /// Called whenever AutoUpdate's window app opens.
    var onLaunch: (() -> Void)?

    init(state: AppState) {
        self.state = state
    }

    // MARK: - Remembered between launches and restarts

    /// The AutoUpdate process the user chose Show for.
    private var shownPID: Int32 {
        get { Int32(defaults.integer(forKey: DefaultsKey.shownPID)) }
        set { defaults.set(Int(newValue), forKey: DefaultsKey.shownPID) }
    }

    /// Every update the user has been shown, as "MSWD2019 16.115.2". The newest are kept.
    private var shownVersions: [String] {
        get { defaults.stringArray(forKey: DefaultsKey.shownVersions) ?? [] }
        set { defaults.set(Array(newValue.suffix(Self.shownVersionsKept)), forKey: DefaultsKey.shownVersions) }
    }

    private func recordShown(_ updates: [PendingUpdate]) {
        var shown = shownVersions
        for key in updates.map(\.key) where !shown.contains(key) { shown.append(key) }
        shownVersions = shown
    }

    // MARK: - AutoUpdate opening and closing

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        let names = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in names {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                else { return }
                let kind = note.name
                MainActor.assumeIsolated {
                    if app.bundleIdentifier == AutoUpdateWatcher.bundleID {
                        self?.handle(kind, app)
                    } else if kind == NSWorkspace.didActivateApplicationNotification,
                              app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                        self?.lastOtherApp = app
                    }
                }
            }
            observers.append(observer)
        }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
            .first(where: { !$0.isTerminated }) {
            launched(running)
        }
    }

    private func handle(_ name: Notification.Name, _ app: NSRunningApplication) {
        switch name {
        case NSWorkspace.didLaunchApplicationNotification:
            launched(app)
        case NSWorkspace.didTerminateApplicationNotification:
            if autoUpdateApp == nil || autoUpdateApp == app { terminated() }
        default:
            hideIfNeeded()
        }
    }

    private func launched(_ app: NSRunningApplication) {
        logger.info("AutoUpdate opened, pid \(app.processIdentifier)")
        autoUpdateApp = app
        isAwaitingCheck = false
        if state.isUpdating {
            // Update now is running: AutoUpdate's prompts must be seen.
            state.isShownByUser = true
            logger.info("AutoUpdate left visible: Update now is running")
        } else if app.processIdentifier == shownPID || (showNextLaunchUntil.map { $0 > Date() } ?? false) {
            // Already the user's: chosen with Show, or opened by this app to show it.
            showNextLaunchUntil = nil
            shownPID = app.processIdentifier
            state.isShownByUser = true
            logger.info("AutoUpdate left to the user")
        } else if state.quitsAutoUpdateOnLaunch && !isCountdownShowing {
            // Quit as soon as it opens, so it isn't in the app switcher or the Dock; the M shows
            // that updates are waiting.
            state.isShownByUser = false
            wasQuitUnchecked = true
            quitQuietly(app)
            onLaunch?()
            return
        } else if !state.isDeferred && !shownVersions.isEmpty {
            isAwaitingCheck = true
            state.isShownByUser = true
            logger.info("AutoUpdate left visible while its updates are compared with those already shown")
        } else {
            state.isShownByUser = false
        }
        state.isAutoUpdateRunning = true
        if !state.isShownByUser { hideRepeatedly() }
        onLaunch?()
    }

    private func terminated() {
        logger.info("AutoUpdate closed")
        autoUpdateApp = nil
        isAwaitingCheck = false
        isQuitting = false
        shownPID = 0
        if isAssumedWaiting, state.isShownByUser {
            // The user has seen AutoUpdate for themselves and closed it. Without msupdate nothing else
            // would ever turn the M back.
            isAssumedWaiting = false
            state.hasUpdatesWaiting = false
        }
        state.isShownByUser = false
        state.isAutoUpdateRunning = false
    }

    /// msupdate has answered with what AutoUpdate is offering, or given no answer (nil).
    func pendingChecked(_ result: [PendingUpdate]?) {
        if result != nil {
            isAssumedWaiting = false
        } else if wasQuitUnchecked {
            logger.notice("msupdate gave no answer after AutoUpdate was quit; updates taken to be waiting")
            isAssumedWaiting = true
            state.hasUpdatesWaiting = true
        }
        wasQuitUnchecked = false
        guard state.isAutoUpdateRunning else { return }
        let deciding = isAwaitingCheck
        isAwaitingCheck = false
        guard let result else {
            logger.info("msupdate gave no answer; AutoUpdate left as it is")
            return
        }
        let shown = Set(shownVersions)
        if deciding, result.contains(where: { !shown.contains($0.key) }) {
            logger.info("AutoUpdate offers a new update: hiding it")
            state.isShownByUser = false
            hideIfNeeded()
            return
        }
        if state.isShownByUser {
            if let autoUpdateApp { shownPID = autoUpdateApp.processIdentifier }
            recordShown(result)
        }
    }

    // MARK: - Hiding

    private var shouldHide: Bool { state.isAutoUpdateRunning && !state.isShownByUser && !state.isUpdating }

    /// Hides AutoUpdate if it has come forward without the user choosing Show. A hidden app can
    /// still hold the menu bar and the keyboard, so the app the user was using gets them back.
    func hideIfNeeded() {
        guard shouldHide, let autoUpdateApp, !autoUpdateApp.isTerminated else { return }
        if !autoUpdateApp.isHidden {
            let hidden = autoUpdateApp.hide()
            logger.info("Hid AutoUpdate: \(hidden)")
        }
        if autoUpdateApp.isActive { returnFocus() }
    }

    private func returnFocus() {
        guard let app = lastOtherApp, !app.isTerminated, let url = app.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, activates: true, addsToRecentItems: false)
    }

    /// AutoUpdate brings itself forward as it finishes opening, so hide it several times early on.
    private func hideRepeatedly() {
        Task { [weak self] in
            for pause in Self.hideSchedule {
                if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
                self?.hideIfNeeded()
            }
        }
    }

    // MARK: - Show and Defer

    /// Show: clears any deferral, brings AutoUpdate to the front and leaves it visible, opening it if closed.
    func show() {
        logger.info("Show")
        isAwaitingCheck = false
        state.deferUntil = nil
        state.isShownByUser = true
        guard let autoUpdateApp, !autoUpdateApp.isTerminated else {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
            showNextLaunchUntil = Date().addingTimeInterval(Self.showLaunchWindow)
            NSWorkspace.shared.openApplication(at: url, activates: true)
            return
        }
        shownPID = autoUpdateApp.processIdentifier
        if state.pendingCheck == .done { recordShown(state.pending) }
        autoUpdateApp.unhide()
        if let url = autoUpdateApp.bundleURL {
            NSWorkspace.shared.openApplication(at: url, activates: true)
        }
    }

    /// Quits AutoUpdate without it being seen: hidden first, and the app the user was using keeps the
    /// keyboard. It can ignore a quit while it finishes opening, so it is asked again; if it still
    /// hasn't quit after about 10 seconds it is hidden instead.
    private func quitQuietly(_ app: NSRunningApplication) {
        logger.info("Quitting AutoUpdate quietly")
        isQuitting = true
        let wasActive = app.isActive
        Task { [weak self] in
            for pause in Self.quitSchedule {
                if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
                guard let self, isQuitting, !app.isTerminated else { return }
                if !app.isHidden { app.hide() }
                app.terminate()
            }
            guard let self, isQuitting, !app.isTerminated else { return }
            logger.info("AutoUpdate didn't quit; hidden instead")
            isQuitting = false
            state.isAutoUpdateRunning = true
            hideIfNeeded()
        }
        if wasActive { returnFocus() }
    }

    /// The setting changed to quit AutoUpdate: quit it now if it is only hidden.
    func applyQuitSetting() {
        guard state.quitsAutoUpdateOnLaunch, let autoUpdateApp, !autoUpdateApp.isTerminated,
              !state.isShownByUser, !state.isUpdating, !isCountdownShowing
        else { return }
        quitQuietly(autoUpdateApp)
    }

    /// Brings AutoUpdate to the front, opening it if it isn't running (Update now is installing).
    func bringForward() {
        let running = autoUpdateApp.flatMap { $0.isTerminated ? nil : $0 }
        running?.unhide()
        guard let url = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
        else { return }
        logger.info("Update now: AutoUpdate brought forward")
        NSWorkspace.shared.openApplication(at: url, activates: true, addsToRecentItems: false)
    }

    /// Quits AutoUpdate's window app.
    func quitAutoUpdate() {
        guard let autoUpdateApp, !autoUpdateApp.isTerminated else { return }
        logger.info("Quitting AutoUpdate")
        autoUpdateApp.terminate()
    }

    /// Defer: keep AutoUpdate hidden and the M out of the alert colour until the given time.
    func deferAlert(until date: Date) {
        logger.info("Deferred until \(date.formatted(), privacy: .public)")
        isAwaitingCheck = false
        shownPID = 0
        state.deferUntil = date
        state.isShownByUser = false
        if state.quitsAutoUpdateOnLaunch, let autoUpdateApp, !autoUpdateApp.isTerminated, !state.isUpdating {
            quitQuietly(autoUpdateApp)
        } else {
            hideIfNeeded()
        }
    }
}
