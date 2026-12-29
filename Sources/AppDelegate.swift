import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// The status item's name, under which macOS remembers where the user put the M.
    private static let statusItemAutosaveName = "M363DeferM"
    /// The M's first place, counted from the right-hand end of the menu bar.
    private static let statusItemInitialPosition = 120.0
    /// How often the M, AutoUpdate and the notch are checked.
    private static let tickInterval: Duration = .seconds(3)
    /// How often the Microsoft apps' versions on disk are compared.
    private static let buildCheckInterval: TimeInterval = 60
    /// How often what is waiting is checked while the M is in the alert colour or sleeping, or after a
    /// check that msupdate didn't answer.
    private static let resyncInterval: TimeInterval = 3600
    /// How long after a change the notch check waits, so the menu bar has settled.
    private static let notchCheckDelay: Duration = .milliseconds(800)
    /// How long after Welcome's Continue click Settings opens.
    private static let settingsAfterWelcomeDelay: TimeInterval = 0.2

    /// "Deferred until 27-Nov 21:00".
    private static let deferredUntilFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd-MMM HH:mm"
        return formatter
    }()

    /// What the M is drawn as.
    private enum MenuBarLook: Equatable {
        case plain, sleeping, alert(AlertColor)
    }

    private let state = AppState()
    private lazy var watcher = AutoUpdateWatcher(state: state)
    private lazy var runner = UpdateRunner(state: state, watcher: watcher)
    private lazy var windows = WindowPresenter { [weak self] in self?.statusItem?.button?.window?.screen }
    private lazy var updateNow = UpdateNowCoordinator(state: state, watcher: watcher, runner: runner,
                                                      windows: windows)
    /// M363-Defer's own updates (Sparkle).
    private lazy var selfUpdater = SelfUpdater()

    private var statusItem: NSStatusItem!
    private var showItem: NSMenuItem!
    private var updateNowItem: NSMenuItem!
    private var deferItem: NSMenuItem!
    private var selfUpdateItem: NSMenuItem!
    private var hideItem: NSMenuItem!
    private var deferredInfoItem: NSMenuItem!
    private var deferredSeparator: NSMenuItem!

    /// Redraws the plain M when the menu bar turns light or dark.
    private var appearanceObserver: NSKeyValueObservation?
    private var appearanceName: NSAppearance.Name?
    /// What the M was last drawn as, so it is only redrawn when that changes.
    private var drawnLook: MenuBarLook?
    /// A notch check is already waiting to run.
    private var isNotchCheckScheduled = false
    /// The notice has been shown for this time AutoUpdate is waiting.
    private var isNoticeShown = false
    /// With Auto-hide on, when the M hides, once it is no longer needed. Nil while it is needed or hidden.
    private var hideAt: Date?
    private var isMenuOpen = false
    /// The user chose Hide now: the M stays hidden, Auto-hide on or off, until something needs
    /// attention or M363-Defer is started or opened again.
    private var isHiddenByUser = false

    /// Something needs attention: updates waiting, deferred, or Update now under way. The M is then in
    /// the alert colour or sleeping, and Hide now is unavailable.
    private var needsAttention: Bool { state.isAlertActive || state.isUpdating || state.isDeferred }

    // MARK: - Checking what is waiting

    // One check at a time, at least hourly while the M is in the alert colour or sleeping, and whenever
    // a Microsoft app's version changes on disk (an update made without M363-Defer).
    private var isResyncing = false
    private var isCheckingDeferralEnd = false
    private var lastResync = Date.distantPast
    private var lastBuildCheck = Date.distantPast
    private var buildSignature: String?

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        makeStatusItem()
        statusItem.menu = makeMenu()
        observeAppearance()
        wireCallbacks()
        // A run carried on from before a restart first, so AutoUpdate isn't quit in the middle of it;
        // otherwise a countdown that was on screen comes back.
        runner.resumeIfNeeded()
        updateNow.resumeIfNeeded()
        watcher.start()

        registerLoginItem()
        if state.isFirstLaunch { openWelcome() }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleNotchCheck() }
        }

        showForAutoHideDelay()
        Task { await state.refreshReleases() }
        resync("launch")
        startTimer()
    }

    /// Opening the app again while it runs shows its settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showForAutoHideDelay()
        openSettings()
        return false
    }

    private func makeStatusItem() {
        // The M starts at the right-hand end, beside the clock. macOS drops the leftmost icons first
        // when a menu bar runs out of room (beside a notch, or on a narrower display), and a new icon
        // starts leftmost. Once placed, macOS remembers where the user moves it (Command-drag).
        let positionKey = DefaultsKey.statusItemPosition(Self.statusItemAutosaveName)
        if UserDefaults.standard.object(forKey: positionKey) == nil {
            UserDefaults.standard.set(Self.statusItemInitialPosition, forKey: positionKey)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = Self.statusItemAutosaveName
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        showItem = menu.addItem(withTitle: "Show", action: #selector(showAutoUpdate), keyEquivalent: "")
        updateNowItem = menu.addItem(withTitle: "Update now", action: #selector(chooseUpdateNow), keyEquivalent: "")
        deferItem = menu.addItem(withTitle: "Defer…", action: #selector(openDefer), keyEquivalent: "")
        let detailsItem = menu.addItem(withTitle: "Details", action: #selector(openDetails), keyEquivalent: "")
        menu.addItem(.separator())
        let aboutItem = menu.addItem(withTitle: "About", action: #selector(openAbout), keyEquivalent: "")
        selfUpdateItem = menu.addItem(withTitle: selfUpdater.menuTitle, action: #selector(checkForSelfUpdates),
                                      keyEquivalent: "")
        let helpItem = menu.addItem(withTitle: "Help", action: #selector(openHelp), keyEquivalent: "")
        menu.addItem(.separator())
        let settingsItem = menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        hideItem = menu.addItem(withTitle: "Hide now", action: #selector(hideNow), keyEquivalent: "")
        let quitItem = menu.addItem(withTitle: "Quit M363-Defer", action: #selector(quit), keyEquivalent: "q")
        // While deferred: "Deferred until 27-Nov 21:00", greyed out, at the bottom.
        deferredSeparator = .separator()
        menu.addItem(deferredSeparator)
        deferredInfoItem = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
        deferredInfoItem.isEnabled = false
        let items = [showItem, updateNowItem, deferItem, detailsItem, aboutItem, selfUpdateItem, helpItem,
                     settingsItem, hideItem, quitItem]
        for menuItem in items {
            menuItem?.target = self
        }
        return menu
    }

    private func observeAppearance() {
        // Setting the image can itself report an appearance change, so only a real light/dark switch redraws.
        appearanceObserver = statusItem.button?.observe(\.effectiveAppearance) { [weak self] button, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let name = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
                    guard name != self.appearanceName else { return }
                    self.appearanceName = name
                    self.drawnLook = nil
                    self.refresh()
                }
            }
        }
    }

    private func wireCallbacks() {
        state.onChange = { [weak self] in self?.refresh() }
        watcher.onLaunch = { [weak self] in self?.alertBegan() }
        state.onPendingChecked = { [weak self] result in self?.watcher.pendingChecked(result) }
        state.onQuitSettingChanged = { [weak self] in self?.watcher.applyQuitSetting() }
        runner.onFinished = { [weak self] in self?.resync("update finished") }
        runner.onStarted = { [weak self] in self?.updateNow.runDidStart() }
        updateNow.onCancel = { [weak self] in self?.presentDefer(mode: .hours) }
    }

    /// A login item for this copy in /Applications, registered once for each place it's installed.
    private func registerLoginItem() {
        let path = Bundle.main.bundleURL.path
        guard path.hasPrefix("/Applications/"),
              UserDefaults.standard.string(forKey: DefaultsKey.loginItemPath) != path else { return }
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(path, forKey: DefaultsKey.loginItemPath)
        } catch {
            logger.error("Login item: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func startTimer() {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tickInterval)
                self?.tick()
            }
        }
    }

    // MARK: - The menu

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let waiting = state.isAutoUpdateRunning || state.hasUpdatesWaiting || state.isDeferred
        showItem.isEnabled = state.isAutoUpdateRunning || state.hasUpdatesWaiting
        updateNowItem.isEnabled = waiting && !runner.isRunning && !updateNow.isActive
        deferItem.isEnabled = waiting && !runner.isRunning && !updateNow.isStartingRun
        hideItem.isEnabled = !needsAttention
        let deferredText = deferredUntilText
        deferredInfoItem.title = deferredText ?? ""
        deferredInfoItem.isHidden = deferredText == nil
        deferredSeparator.isHidden = deferredText == nil
        selfUpdateItem.title = selfUpdater.menuTitle
        selfUpdateItem.isEnabled = selfUpdater.canCheck
    }

    /// "Deferred until 27-Nov 21:00" while a deferral is pending.
    private var deferredUntilText: String? {
        guard state.isDeferred, let until = state.deferUntil else { return nil }
        return "Deferred until \(Self.deferredUntilFormatter.string(from: until))"
    }

    // MARK: - The M

    /// Brings the M, its tooltip and the notice into line with the state. Called after every change.
    private func refresh() {
        // Ending a deferral changes the state, which calls this again.
        if endDeferralIfDue() { return }
        updateVisibility()
        drawM()
        let tip = deferredUntilText
        if statusItem.button?.toolTip != tip { statusItem.button?.toolTip = tip }
        updateNotice()
    }

    /// Shows or hides the M. With Auto-hide on, the M is needed only while something
    /// needs attention: updates waiting (in the alert colour), deferred (the sleeping M, in the menu
    /// bar's ink), or Update now under way, including an app left open until the user deals with it;
    /// and while its menu is open. Once it isn't, it stays for `AppState.autoHideDelay` before it hides.
    private func updateVisibility() {
        // Back once something needs attention; from then on Auto-hide decides as usual.
        if isHiddenByUser, needsAttention { isHiddenByUser = false }
        let isNeeded = !state.autoHide || needsAttention || isMenuOpen
        let visible: Bool
        if isHiddenByUser {
            hideAt = nil
            visible = false
        } else if isNeeded {
            hideAt = nil
            visible = true
        } else {
            // Showing but no longer needed: the wait starts. Already hidden: it stays hidden.
            if hideAt == nil, statusItem.isVisible { hideAt = Date().addingTimeInterval(AppState.autoHideDelay) }
            visible = hideAt.map { Date() < $0 } ?? false
            if !visible { hideAt = nil }
        }
        if statusItem.isVisible != visible { statusItem.isVisible = visible }
    }

    /// Draws the M for the state, if that differs from how it was last drawn.
    private func drawM() {
        let alerting = state.isAlertActive || state.isUpdating
        let look: MenuBarLook = state.isDeferred ? .sleeping : alerting ? .alert(state.alertColor) : .plain
        guard look != drawnLook else { return }
        drawnLook = look
        switch look {
        case .sleeping:
            statusItem.length = NSStatusItem.variableLength
            // In the plain ink, so the change to the alert colour when the deferral ends stands out.
            statusItem.button?.image = MIcon.sleeping(color: MIcon.ink)
        case .alert(let color):
            statusItem.length = NSStatusItem.squareLength
            statusItem.button?.image = MIcon.image(color: color.color)
        case .plain:
            statusItem.length = NSStatusItem.squareLength
            statusItem.button?.image = MIcon.image(color: MIcon.ink)
        }
    }

    /// Closes the notice once it isn't needed, or has the notch checked in case it is.
    private func updateNotice() {
        if state.isShownByUser || state.isUpdating { windows.close(.notice) }
        if state.isAlertActive {
            scheduleNotchCheck()
        } else {
            windows.close(.notice)
            if !state.isAutoUpdateRunning && !state.hasUpdatesWaiting { isNoticeShown = false }
        }
    }

    /// Brings the M into the menu bar when M363-Defer starts or is opened again; with Auto-hide on and
    /// nothing needing attention, it hides `AppState.autoHideDelay` later.
    private func showForAutoHideDelay() {
        isHiddenByUser = false
        hideAt = Date().addingTimeInterval(AppState.autoHideDelay)
        statusItem.isVisible = true
        refresh()
    }

    /// Ends a deferral whose time has come: Update now starts if anything is still waiting. Returns
    /// true if it ended one (clearing it redraws the M).
    @discardableResult
    private func endDeferralIfDue() -> Bool {
        guard let until = state.deferUntil, until <= Date() else { return false }
        logger.notice("Deferral ended")
        windows.close(.defer)
        state.deferUntil = nil
        deferralEnded()
        return true
    }

    private func tick() {
        endDeferralIfDue()
        if let hideAt, Date() >= hideAt { refresh() }
        watcher.hideIfNeeded()
        checkNotch()
        let now = Date()
        if now.timeIntervalSince(lastBuildCheck) >= Self.buildCheckInterval {
            lastBuildCheck = now
            let signature = OfficeApp.buildSignature(of: OfficeApp.all)
            if let buildSignature, signature != buildSignature, !runner.isRunning {
                logger.notice("A Microsoft app's version changed")
                Task { await state.refreshReleases(force: true) }
                resync("version changed")
            }
            buildSignature = signature
        }
        let keepsChecking = state.isAlertActive || state.isDeferred || state.pendingCheck == .failed
        if keepsChecking, now.timeIntervalSince(lastResync) >= Self.resyncInterval {
            resync("hourly")
        }
    }

    // MARK: - What is waiting

    /// Asks msupdate what is waiting. If nothing is (the user updated without M363-Defer), any deferral
    /// is cleared, AutoUpdate is quit unless the user has it open, and the M goes back to normal.
    private func resync(_ reason: String) {
        guard !isResyncing, !isCheckingDeferralEnd, !runner.isRunning, !updateNow.isActive else { return }
        isResyncing = true
        lastResync = Date()
        Task { [weak self] in
            guard let self else { return }
            let result = await state.checkPending()
            isResyncing = false
            logger.notice("Checked what is waiting (\(reason, privacy: .public))")
            guard result?.isEmpty == true, !runner.isRunning, !updateNow.isActive else { return }
            if state.isDeferred {
                logger.notice("Nothing waiting any more: deferral cleared")
                state.deferUntil = nil
            }
            settleNothingWaiting()
        }
    }

    /// When a deferral ends, Update now's countdown starts only if something is still waiting.
    private func deferralEnded() {
        guard !isCheckingDeferralEnd else { return }
        isCheckingDeferralEnd = true
        Task { [weak self] in
            guard let self else { return }
            let result = await state.checkPending()
            isCheckingDeferralEnd = false
            if result?.isEmpty == true {
                logger.notice("Deferral ended: nothing waiting any more")
                settleNothingWaiting()
            } else {
                updateNow.start(userInitiated: false)
            }
        }
    }

    /// Nothing is waiting: AutoUpdate is quit unless the user has it open or Update now is running.
    private func settleNothingWaiting() {
        if state.isAutoUpdateRunning, !state.isShownByUser, !state.isUpdating { watcher.quitAutoUpdate() }
    }

    private func alertBegan() {
        isNoticeShown = false
        state.alertBegan()
    }

    // MARK: - Notch

    private func scheduleNotchCheck() {
        guard !isNotchCheckScheduled else { return }
        isNotchCheckScheduled = true
        Task { [weak self] in
            try? await Task.sleep(for: Self.notchCheckDelay)
            self?.isNotchCheckScheduled = false
            self?.checkNotch()
        }
    }

    /// While AutoUpdate is waiting, if the M cannot be seen, show the notice in its place.
    private func checkNotch() {
        guard state.isAlertActive, !state.isShownByUser, !state.isUpdating, !updateNow.isActive, !isNoticeShown
        else { return }
        if MenuBarPlacement.isObscured(statusItem) {
            isNoticeShown = true
            openNotice()
        }
    }

    // MARK: - Menu choices

    @objc private func showAutoUpdate() {
        windows.close(.notice)
        windows.close(.defer)
        watcher.show()
    }

    /// Update now, chosen from the menu or the notice.
    @objc private func chooseUpdateNow() {
        updateNow.start(userInitiated: true)
    }

    /// Defer…, from the menu or the notice. During Update now's countdown it does what the dialog's Cancel
    /// does: a countdown left running would end the deferral and update anyway.
    @objc private func openDefer() {
        if updateNow.isShowing {
            updateNow.cancel()
        } else {
            presentDefer(mode: .hours)
        }
    }

    private func presentDefer(mode: DeferView.Mode) {
        let view = DeferView(
            mode: mode,
            onDefer: { [weak self] date in
                guard let self else { return }
                windows.close(.defer)
                windows.close(.notice)
                watcher.deferAlert(until: date)
            },
            onCancel: { [weak self] in self?.windows.close(.defer) }
        )
        windows.present(.defer, title: "Defer", view: view)
    }

    @objc private func openDetails() {
        let view = DetailsView(state: state, onClose: { [weak self] in self?.windows.close(.details) })
        windows.present(.details, title: "Details", view: view)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func checkForSelfUpdates() {
        selfUpdater.checkNow()
    }

    @objc private func openAbout() {
        let view = AboutView(
            onWelcome: { [weak self] in self?.openWelcome() },
            onHelp: { [weak self] in self?.openHelp() },
            onLicense: { [weak self] in self?.openLicense() }
        )
        windows.present(.about, title: "", view: view, plain: true)
    }

    private func openLicense() {
        let view = LicenseView(onClose: { [weak self] in self?.windows.close(.license) })
        windows.present(.license, title: "MIT License", view: view, beside: windows.visibleWindow(.about))
    }

    /// From About, Help opens beside it so About stays in view.
    @objc private func openHelp() {
        let view = HelpView(onClose: { [weak self] in self?.windows.close(.help) })
        windows.present(.help, title: "M363-Defer Help", view: view, beside: windows.visibleWindow(.about))
    }

    /// The first time the app opens: thanks, what it does and the permission Update now needs; then Settings.
    private func openWelcome() {
        let view = WelcomeView(model: WelcomeModel()) { [weak self] in
            self?.windows.close(.welcome)
            // Deferred until the click has finished: a window created inside it draws its switches incorrectly.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.settingsAfterWelcomeDelay) {
                self?.openSettings()
            }
        }
        // From About, it opens beside it so About stays in view, as Help does.
        windows.present(.welcome, title: "", view: view, plain: true, beside: windows.visibleWindow(.about))
    }

    /// Hides the M at once, Auto-hide on or off, while nothing needs attention.
    @objc private func hideNow() {
        guard !needsAttention else { return }
        isHiddenByUser = true
        refresh()
    }

    @objc private func openSettings() {
        let view = SettingsView(state: state, selfUpdater: selfUpdater,
                                onClose: { [weak self] in self?.windows.close(.settings) })
        windows.present(.settings, title: "M363-Defer", view: view)
    }

    private func openNotice() {
        let view = NoticeView(
            state: state,
            onShow: { [weak self] in self?.showAutoUpdate() },
            onUpdateNow: { [weak self] in self?.updateNow.start(userInitiated: true) },
            onDefer: { [weak self] in self?.openDefer() },
            onDetails: { [weak self] in self?.openDetails() },
            onAbout: { [weak self] in self?.openAbout() }
        )
        windows.presentPanel(.notice, title: "M363-Defer", view: view, closable: true, centered: false)
        logger.info("Notice shown in place of the M")
    }
}
