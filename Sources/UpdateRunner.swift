import AppKit

/// Update now: closes the Microsoft apps with nothing unsaved, has msupdate install, then once the install
/// is complete reopens the apps it closed, 5 seconds apart in the order their updates finished, and quits
/// AutoUpdate when everything is done.
@MainActor
final class UpdateRunner {
    static let reopenInterval: TimeInterval = 5
    /// How often the apps left open are checked again to see whether they can be closed now.
    private static let recheckInterval: TimeInterval = 60
    /// A run older than this is given up: an app left open that long is left for the user to update
    /// in AutoUpdate, and a run saved that long ago is out of date.
    private static let maxRunAge: TimeInterval = 3 * 3600
    /// How often the run is checked for updated builds and apps ready to reopen.
    private static let monitorInterval: Duration = .seconds(1)
    /// How long after the install starts AutoUpdate is brought to the front.
    private static let bringForwardDelay: Duration = .seconds(1)
    /// How long msupdate is given to return by itself once AutoUpdate's new build is in place.
    private static let selfUpdateGrace: TimeInterval = 30
    /// How often an install of AutoUpdate's own update looks for its new build.
    private static let selfUpdatePollInterval: Duration = .seconds(5)
    /// The most rounds of installs one Update now runs, so an update that keeps being listed can't loop.
    private static let maxInstallRounds = 5
    /// How many times, `quitPollInterval` apart, an app asked to quit is checked: 30 seconds in all.
    private static let quitPolls = 60
    private static let quitPollInterval: Duration = .milliseconds(500)

    private let state: AppState
    private let watcher: AutoUpdateWatcher
    /// Saved to disk whenever it changes.
    private var run: UpdateRun? { didSet { if run != oldValue { save() } } }
    private var monitor: Task<Void, Never>?
    /// When the apps left open were last checked again, and whether a check is under way.
    private var lastRecheck = Date()
    private var isRechecking = false

    /// Called once a run is saved on disk, so the countdown's own record can go.
    var onStarted: (() -> Void)?
    /// Called when a run is done, so what is waiting can be checked again.
    var onFinished: (() -> Void)?

    init(state: AppState, watcher: AutoUpdateWatcher) {
        self.state = state
        self.watcher = watcher
    }

    var isRunning: Bool { run != nil }

    // MARK: - Starting

    /// Carries on a run that was under way when this app last quit (after an update of M363-Defer
    /// itself, a crash or a restart of the Mac), from the stage it had reached.
    func resumeIfNeeded() {
        guard let saved = StateFile.read(UpdateRun.self, from: StateFile.updateRun) else { return }
        // Too old, or dated further ahead than any clock change explains: not to be trusted.
        guard abs(Date().timeIntervalSince(saved.startedAt)) < Self.maxRunAge else {
            finish(quitAutoUpdate: false)
            return
        }
        let stage = saved.stage.rawValue
        logger.notice("Update now: carrying on from before this app restarted (\(stage, privacy: .public))")
        run = saved
        state.isUpdating = true
        startMonitor()
        if saved.stage != .reopening { Task { await runStages() } }
        // A later install for apps that were left open, cut off by the restart.
        let unfinished = saved.retried.filter { saved.retryFinishedAt[$0] == nil && !saved.reopened.contains($0) }
        if saved.stage == .reopening, !unfinished.isEmpty {
            isRechecking = true
            Task {
                await installRetry(unfinished.compactMap(OfficeApp.init(bundleID:)))
                isRechecking = false
                lastRecheck = Date()
            }
        }
    }

    /// Starts a run with what the Update now dialog found, once its checks have answered. Returns when
    /// everything is installed, or at once if there was nothing to do.
    func proceed(with model: UpdateNowModel) async {
        guard run == nil else { return }
        while !model.hasScanned || !model.hasCheckedPending { try? await Task.sleep(for: .milliseconds(300)) }
        let kept = Set(model.keptOpen.map(\.app.bundleID))
        state.deferUntil = nil
        guard let pending = model.pending else {
            // msupdate couldn't say what is waiting: close nothing, and show AutoUpdate instead.
            logger.info("Update now: msupdate gave no answer; AutoUpdate shown instead")
            watcher.show()
            return
        }
        let pendingIDs = Set(pending.map(\.id))
        if pending.isEmpty {
            // Nothing to install: AutoUpdate is only open from its own check, so it is quit and the M
            // goes back to the menu bar colour.
            logger.info("Update now: nothing waiting; quitting AutoUpdate")
            state.hasUpdatesWaiting = false
            watcher.quitAutoUpdate()
            return
        }
        var newRun = UpdateRun()
        newRun.keptOpen = Array(kept)
        for app in OfficeApp.all where pendingIDs.contains(app.autoUpdateID) {
            newRun.buildsBefore[app.bundleID] = app.installedBuild ?? ""
            if !kept.contains(app.bundleID), app.runningApplication != nil { newRun.toClose.append(app.bundleID) }
        }
        newRun.installIDs = pendingIDs.sorted()
        state.isUpdating = true
        // On disk before anything is closed, so a restart from here on carries on.
        run = newRun
        onStarted?()
        await runStages()
    }

    // MARK: - Closing and installing

    /// Runs the stages from wherever the saved run is: closing, then installing. Reopening is
    /// `reopenWhenReady()`.
    private func runStages() async {
        if run?.stage == .closing {
            await closeApps()
            // Everything waiting is installed, the apps left open included: AutoUpdate holds their
            // updates until the user closes them, then carries on by itself.
            run?.stage = .installing
        }
        startMonitor()
        guard run?.stage == .installing else { return }
        let ids = run?.installIDs ?? []
        await runInstall(ids: ids, startsRound: true)
        if await addRemainingUpdates(after: ids) {
            await runStages()
            return
        }
        run?.isInstallFinished = true
        run?.installFinishedAt = Date()
        run?.stage = .reopening
    }

    /// After each round, AutoUpdate is asked again what is waiting. It lists the updates it held back
    /// (its own update comes first, alone) and newer ones that build on what was just installed, so a
    /// Mac left for weeks may need several rounds. Another round closes the apps that are now safe to
    /// close and installs everything listed, apps left open included. Not added: updates waiting only
    /// because their app is open (AutoUpdate installs them when the user closes it), and updates tried
    /// in the round just finished that didn't install. At most `maxInstallRounds` rounds run. Returns
    /// whether another round was set up.
    private func addRemainingUpdates(after attempted: [String]) async -> Bool {
        guard let round = run?.installRound, round < Self.maxInstallRounds,
              let pending = await state.checkPending(), let current = run else { return false }
        let waitingForUser = Set(current.keptOpen.compactMap(OfficeApp.init(bundleID:))
            .filter { $0.runningApplication != nil }.map(\.autoUpdateID))
        let ids = Set(pending.map(\.id)).filter { id in
            guard !waitingForUser.contains(id) else { return false }
            guard attempted.contains(id) else { return true }
            // Tried last round: again only if that installed and a newer update is now listed.
            guard let before = current.roundStartBuilds[id] else { return false }
            return MSUpdate.build(ofID: id) != before
        }
        guard !ids.isEmpty else { return false }
        let list = ids.sorted().joined(separator: " ")
        logger.notice("Update now: round \(round + 1), installing \(list, privacy: .public)")
        let apps = OfficeApp.all.filter { ids.contains($0.autoUpdateID) }
        let builds = apps.map { ($0.bundleID, $0.installedBuild ?? "") }
        var toKeepOpen: [String] = []
        var toClose: [String] = []
        for app in apps where app.runningApplication != nil {
            guard !current.keptOpen.contains(app.bundleID), !current.closedApps.contains(app.bundleID)
            else { continue }
            if await OfficeChecks.reasonToKeepOpen(app) != nil {
                toKeepOpen.append(app.bundleID)
            } else {
                toClose.append(app.bundleID)
            }
        }
        // `reopenWhenReady()` goes on recording to the run while the apps are asked, so the round is
        // added to the run as it is now, not to the copy read before.
        guard var updated = run else { return false }
        updated.buildsBefore.merge(builds) { first, _ in first }
        updated.keptOpen += toKeepOpen
        updated.toClose += toClose
        updated.installIDs = ids.sorted()
        updated.installRound = round + 1
        updated.roundStartBuilds = [:]
        updated.stage = .closing
        run = updated
        return true
    }

    /// Closes every app with an update waiting and nothing unsaved, recording each as it goes. Each is
    /// asked again just before it is closed: the first check was made when the countdown started, and
    /// since then a document may have been changed or a Teams call joined.
    private func closeApps() async {
        for bundleID in run?.toClose ?? [] {
            guard let current = run, !current.closedApps.contains(bundleID), !current.keptOpen.contains(bundleID),
                  let app = OfficeApp(bundleID: bundleID) else { continue }
            guard let running = app.runningApplication else {
                // Already closed before a restart (or by the user): reopened with the others.
                run?.closedApps.append(bundleID)
                continue
            }
            if await OfficeChecks.reasonToKeepOpen(app) != nil {
                run?.keptOpen.append(bundleID)
                logger.notice("Update now: \(app.name, privacy: .public) no longer safe to close, left open")
                continue
            }
            running.terminate()
            if await waitForQuit(running) {
                run?.closedApps.append(bundleID)
                logger.notice("Update now: closed \(app.name, privacy: .public)")
            } else {
                run?.keptOpen.append(bundleID)
                logger.notice("Update now: \(app.name, privacy: .public) didn't close, left open")
            }
        }
    }

    /// Has msupdate install `ids`, then brings Details up to date, before any app reopens.
    ///
    /// After a restart, the install that was under way finishes first. msupdate is then asked again: it
    /// installs anything it didn't get to, and returns at once if nothing is left.
    /// - Parameter startsRound: This is a round of the main install, not a later install for an app left
    ///   open: the round's starting builds are noted, and once the install has started AutoUpdate comes
    ///   to the front, opened if it isn't running.
    private func runInstall(ids: [String], startsRound: Bool) async {
        await waitForEarlierInstall()
        // A round's starting builds are kept across a restart, so they're only noted once.
        if startsRound, run?.roundStartBuilds.isEmpty == true {
            var builds: [String: String] = [:]
            for id in ids { builds[id] = MSUpdate.build(ofID: id) }
            run?.roundStartBuilds = builds
        }
        let selfUpdateFrom = startsRound && ids.contains(MSUpdate.autoUpdateID)
            ? run?.roundStartBuilds[MSUpdate.autoUpdateID] : nil
        logger.notice("Update now: installing \(ids.joined(separator: " "), privacy: .public)")
        async let finished = MSUpdate.install(ids: ids) { [weak self] pid in
            Task { @MainActor in self?.run?.installPID = pid }
        }
        let selfUpdateWatch = Task { [weak self] in
            await self?.stopWaitingOnceAutoUpdateIsUpdated(from: selfUpdateFrom)
        }
        if startsRound {
            try? await Task.sleep(for: Self.bringForwardDelay)
            watcher.bringForward()
        }
        let outcome = await finished ? "completed" : "stopped"
        selfUpdateWatch.cancel()
        logger.notice("Update now: msupdate finished (\(outcome, privacy: .public))")
        await state.refreshReleases(force: true)
        run?.installPID = nil
    }

    /// AutoUpdate replaces itself when it installs its own update, and msupdate can then go on waiting
    /// until its `--wait` runs out, an hour later. Once AutoUpdate's new build is in place and msupdate
    /// hasn't returned within `selfUpdateGrace`, msupdate is stopped and the run carries on.
    private func stopWaitingOnceAutoUpdateIsUpdated(from before: String?) async {
        guard let before else { return }
        var updatedAt: Date?
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.selfUpdatePollInterval)
            guard let build = MSUpdate.autoUpdateBuild, build != before else { continue }
            if updatedAt == nil {
                updatedAt = Date()
                logger.notice("Update now: AutoUpdate has updated itself to build \(build, privacy: .public)")
            }
            guard let since = updatedAt, Date().timeIntervalSince(since) >= Self.selfUpdateGrace,
                  let pid = run?.installPID, MSUpdate.isInstalling(pid: pid) else { continue }
            logger.notice("Update now: msupdate still waiting after AutoUpdate's own update; stopped")
            kill(pid, SIGTERM)
            return
        }
    }

    /// Waits for an msupdate install started before a restart, if it is still running; it is stopped
    /// instead if it was installing AutoUpdate's own update and the new build is already in place.
    private func waitForEarlierInstall() async {
        guard let pid = run?.installPID, MSUpdate.isInstalling(pid: pid) else { return }
        logger.notice("Update now: waiting for the install started before the restart")
        while MSUpdate.isInstalling(pid: pid) {
            if run?.stage == .installing, run?.installIDs.contains(MSUpdate.autoUpdateID) == true,
               let before = run?.roundStartBuilds[MSUpdate.autoUpdateID],
               let build = MSUpdate.autoUpdateBuild, build != before {
                logger.notice("Update now: AutoUpdate's own update is in place; stopped the waiting msupdate")
                kill(pid, SIGTERM)
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func waitForQuit(_ app: NSRunningApplication) async -> Bool {
        for _ in 0..<Self.quitPolls {
            if app.isTerminated { return true }
            try? await Task.sleep(for: Self.quitPollInterval)
        }
        return app.isTerminated
    }

    // MARK: - Reopening

    private func startMonitor() {
        monitor?.cancel()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                self?.reopenWhenReady()
                try? await Task.sleep(for: Self.monitorInterval)
            }
        }
    }

    /// Once msupdate has finished, reopens the apps it closed one at a time, 5 seconds apart, in the order
    /// their new builds appeared (any whose update didn't come through last). An app left open and
    /// updated later is reopened the same way once its own install finishes. When nothing is left,
    /// quits AutoUpdate.
    private func reopenWhenReady() {
        guard var current = run else { monitor?.cancel(); return }
        let now = Date()
        noteUpdatedBuilds(in: &current, at: now)
        reopenReadyApps(in: &current, at: now)
        run = current
        guard current.isInstallFinished else { return }
        if handleKeptOpenApps(in: &current, at: now) { return }
        let ours = current.closedApps + current.keptOpen
        let allReopened = ours.allSatisfy { current.reopened.contains($0) || current.buildsBefore[$0] == nil }
        if allReopened { finish(quitAutoUpdate: true) }
    }

    /// Records when each app's new build first appears on disk.
    private func noteUpdatedBuilds(in current: inout UpdateRun, at now: Date) {
        for bundleID in current.buildsBefore.keys where current.updatedAt[bundleID] == nil {
            guard let app = OfficeApp(bundleID: bundleID),
                  let build = app.installedBuild, build != current.buildsBefore[bundleID] else { continue }
            current.updatedAt[bundleID] = now
            logger.notice("Update now: \(app.name, privacy: .public) updated to \(build, privacy: .public)")
        }
    }

    /// Reopens, one per `reopenInterval`, each app whose install finished at least `reopenInterval` ago.
    /// Only apps this app closed are opened: one left open that the user then quit
    /// stays closed.
    private func reopenReadyApps(in current: inout UpdateRun, at now: Date) {
        func installDone(_ bundleID: String) -> Bool {
            let after: Date?
            if current.closedApps.contains(bundleID) {
                after = current.isInstallFinished ? current.installFinishedAt : nil
            } else {
                // Left open: installed later once safe to close, or by AutoUpdate after the user quit it.
                after = current.retryFinishedAt[bundleID] ?? current.updatedAt[bundleID]
            }
            return after.map { now.timeIntervalSince($0) >= Self.reopenInterval } ?? false
        }
        let ready = (current.closedApps + current.keptOpen)
            .filter { !current.reopened.contains($0) && installDone($0) }
            .sorted { (current.updatedAt[$0] ?? .distantFuture) < (current.updatedAt[$1] ?? .distantFuture) }
        for bundleID in ready {
            guard let app = OfficeApp(bundleID: bundleID) else { continue }
            let wasClosedHere = current.closedApps.contains(bundleID) || current.retried.contains(bundleID)
            if wasClosedHere, app.runningApplication == nil, let url = app.url {
                if let last = current.lastReopenedAt, now.timeIntervalSince(last) < Self.reopenInterval { break }
                NSWorkspace.shared.openApplication(at: url, activates: false)
                current.lastReopenedAt = now
                logger.notice("Update now: reopened \(app.name, privacy: .public)")
            }
            current.reopened.append(bundleID)
        }
    }

    /// Apps left open still have their updates waiting in AutoUpdate: checks them again now and then,
    /// and shows AutoUpdate once so the user can finish. Returns true while any is still waiting.
    private func handleKeptOpenApps(in current: inout UpdateRun, at now: Date) -> Bool {
        let keptWaiting = current.keptOpen.filter { current.updatedAt[$0] == nil && current.buildsBefore[$0] != nil }
        guard !keptWaiting.isEmpty else { return false }
        let toRecheck = keptWaiting.filter { !current.retried.contains($0) }
        if !toRecheck.isEmpty, !isRechecking, now.timeIntervalSince(lastRecheck) >= Self.recheckInterval {
            isRechecking = true
            Task { await recheck(toRecheck) }
        }
        if now.timeIntervalSince(current.startedAt) > Self.maxRunAge {
            finish(quitAutoUpdate: false)
            return true
        }
        if !current.hasShownForKeptOpen {
            if !state.isAutoUpdateRunning || !state.isShownByUser { watcher.show() }
            current.hasShownForKeptOpen = true
            run = current
        }
        return true
    }

    // MARK: - Apps left open

    /// Checks each app left open again. Once one is safe to close (its documents are all saved, Teams is
    /// off the microphone, or the user has quit it), closes it, installs its update and lets
    /// `reopenWhenReady()` reopen it. An app the user quit is not reopened. Each app gets one such try; if
    /// its update still doesn't come through, AutoUpdate stays shown for the user to finish.
    private func recheck(_ bundleIDs: [String]) async {
        defer { isRechecking = false; lastRecheck = Date() }
        var ready: [OfficeApp] = []
        for bundleID in bundleIDs {
            guard let app = OfficeApp(bundleID: bundleID) else { continue }
            guard let running = app.runningApplication else {
                logger.info("Update now: \(app.name, privacy: .public) was quit; installing its update")
                run?.reopened.append(bundleID)
                ready.append(app)
                continue
            }
            // Only Teams and the document apps can say they have become safe to close.
            guard app.isTeams || app.documentClass != nil else { continue }
            guard await OfficeChecks.reasonToKeepOpen(app) == nil, run != nil else { continue }
            running.terminate()
            if await waitForQuit(running) {
                logger.notice("Update now: \(app.name, privacy: .public) now safe to close; closed")
                // Recorded at once, so a restart before its install still installs and reopens it.
                run?.retried.append(bundleID)
                ready.append(app)
            } else {
                logger.info("Update now: \(app.name, privacy: .public) didn't close, still left open")
            }
        }
        guard !ready.isEmpty, run != nil else { return }
        for app in ready where !(run?.retried.contains(app.bundleID) ?? true) { run?.retried.append(app.bundleID) }
        await installRetry(ready)
    }

    /// Installs the updates of apps left open and closed later (or quit by the user).
    private func installRetry(_ apps: [OfficeApp]) async {
        guard !apps.isEmpty, run != nil else { return }
        await runInstall(ids: apps.map(\.autoUpdateID).sorted(), startsRound: false)
        let now = Date()
        for app in apps { run?.retryFinishedAt[app.bundleID] = now }
    }

    // MARK: - Finishing

    private func finish(quitAutoUpdate: Bool) {
        logger.notice("Update now: done")
        monitor?.cancel()
        run = nil
        StateFile.remove(StateFile.updateRun)
        MSUpdate.removeInstallLog()
        state.isUpdating = false
        if quitAutoUpdate { watcher.quitAutoUpdate() }
        onFinished?()
    }

    private func save() {
        if let run { StateFile.write(run, to: StateFile.updateRun) }
    }
}
