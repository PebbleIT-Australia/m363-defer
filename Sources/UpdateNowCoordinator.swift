import AppKit

/// The Update now countdown as kept on disk while it is on screen.
struct SavedCountdown: Codable {
    let deadline: Date
    /// Its full length, so the flashing matches the first 20 seconds and the last 10.
    let seconds: Int

    /// The record could have come from this app: a length Settings allows, and an end no further off
    /// than that. Anything else is a damaged file, and its numbers could be too large to count with.
    var isPlausible: Bool {
        let longest = AppState.countdownRange.upperBound * 60
        return (1...longest).contains(seconds) && deadline.timeIntervalSinceNow <= Double(seconds)
    }
}

/// The Update now dialog and its countdown: kept on disk while on screen, flashing to be noticed,
/// and handing over to `UpdateRunner` when it ends or the user chooses Proceed.
@MainActor
final class UpdateNowCoordinator {
    /// The dialog flashes over its first `flashLeadSeconds` and its last `flashTailSeconds`.
    private static let flashLeadSeconds = 20
    private static let flashTailSeconds = 10
    /// How often the countdown is updated.
    private static let tickInterval: Duration = .milliseconds(250)
    /// A countdown that ended at most this long before this app restarted carries on and proceeds.
    private static let resumeGrace: TimeInterval = 5 * 60
    /// A countdown that ended at most this long before this app restarted starts again from the beginning.
    private static let restartWindow: TimeInterval = 24 * 3600

    private let state: AppState
    private let watcher: AutoUpdateWatcher
    private let runner: UpdateRunner
    private let windows: WindowPresenter
    /// The dialog's model while it is open.
    private var model: UpdateNowModel?
    private var countdownTask: Task<Void, Never>?
    /// The dialog is in its inverted look for a flash.
    private var isInverted = false
    /// The dialog has closed and its run isn't on disk yet: msupdate may still be saying what is waiting,
    /// which can take many seconds with nothing on screen.
    private var isProceeding = false

    /// Cancel was chosen: Defer opens instead.
    var onCancel: (() -> Void)?

    init(state: AppState, watcher: AutoUpdateWatcher, runner: UpdateRunner, windows: WindowPresenter) {
        self.state = state
        self.watcher = watcher
        self.runner = runner
        self.windows = windows
        observeSleep()
    }

    /// The countdown dialog is open.
    var isShowing: Bool { model != nil }

    /// The dialog is open, or has closed and its run is about to begin. Another Update now can't start
    /// meanwhile: it would replace the first one's run, and the apps that had closed would never be
    /// reopened.
    var isActive: Bool { isShowing || isProceeding }

    /// The dialog has closed and its run is about to begin, so it is too late to defer.
    var isStartingRun: Bool { isProceeding }

    /// Opens the Update now dialog and starts its countdown. The dialog checks for unsaved documents at
    /// once and proceeds when the countdown ends; Cancel opens Defer.
    /// - Parameters:
    ///   - userInitiated: The user asked for it, so the dialog takes the keyboard at once and Enter
    ///     proceeds. Otherwise it takes the keyboard only once clicked, so a stray Return can't proceed.
    ///   - resume: A countdown carried on from before a restart: its end time and full length.
    func start(userInitiated: Bool, resume: SavedCountdown? = nil) {
        guard !runner.isRunning, !isActive else { return }
        let total = resume?.seconds ?? state.countdownMinutes * 60
        let deadline = resume?.deadline ?? Date().addingTimeInterval(Double(total))
        let ends = deadline.formatted(date: .omitted, time: .standard)
        logger.notice("Update now: counting down to \(ends, privacy: .public)")
        windows.close(.notice)
        windows.close(.defer)
        let model = UpdateNowModel(deadline: deadline)
        self.model = model
        // On disk, so a restart before it ends (an update of M363-Defer itself, say) brings it back.
        StateFile.write(SavedCountdown(deadline: deadline, seconds: total), to: StateFile.countdown)
        watcher.isCountdownShowing = true
        isInverted = false
        let view = UpdateNowView(
            model: model,
            onCancel: { [weak self] in self?.cancel() },
            onProceed: { [weak self] in self?.proceed() }
        )
        // In front of everything, whichever app is active.
        windows.presentPanel(.update, title: "Update now", view: view, closable: false, centered: true,
                             takesKeyboard: userInitiated ? .now : .onClick)
        Task { await model.scan() }
        // Counted against the deadline, so a long countdown doesn't drift.
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.tickInterval)
                guard let self, let model = self.model, !Task.isCancelled else { return }
                let left = max(0, Int(model.deadline.timeIntervalSinceNow.rounded(.up)))
                if left != model.secondsLeft { model.secondsLeft = left }
                flash(elapsed: total - left, left: left)
                if left == 0 { proceed(); return }
            }
        }
    }

    /// Flashes to be noticed: inverted on odd seconds over the first 20 seconds, and again over the last
    /// 10 seconds. Not with Reduce motion on.
    private func flash(elapsed: Int, left: Int) {
        let inFlashTime = (elapsed < Self.flashLeadSeconds && elapsed % 2 == 1)
            || (left < Self.flashTailSeconds && left % 2 == 1)
        let invert = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && inFlashTime
        guard invert != isInverted else { return }
        isInverted = invert
        windows.window(.update)?.appearance = invert ? Self.invertedAppearance : nil
    }

    /// Dark when the Mac shows light, light when it shows dark.
    private static var invertedAppearance: NSAppearance? {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSAppearance(named: dark ? .aqua : .darkAqua)
    }

    /// At launch: brings back a countdown that was on screen when this app last quit, unless a run is
    /// already carrying on, which takes its place. The countdown carries on with the time left, or
    /// proceeds at once if it ended in the last 5 minutes. One that ended within the last 24 hours (the
    /// Mac was off or asleep) starts again from the beginning, so it is never a surprise; an older one
    /// is discarded, and so is a damaged record.
    func resumeIfNeeded() {
        if runner.isRunning {
            StateFile.remove(StateFile.countdown)
            return
        }
        guard let saved = StateFile.read(SavedCountdown.self, from: StateFile.countdown) else { return }
        guard saved.isPlausible else {
            logger.error("Update now: the saved countdown is damaged; discarded")
            StateFile.remove(StateFile.countdown)
            return
        }
        let overdue = Date().timeIntervalSince(saved.deadline)
        if overdue < Self.resumeGrace {
            logger.notice("Update now: countdown carried on after a restart")
            start(userInitiated: false, resume: saved)
        } else if overdue < Self.restartWindow {
            logger.notice("Update now: countdown ended while M363-Defer wasn't running; starting again")
            StateFile.remove(StateFile.countdown)
            start(userInitiated: false)
        } else {
            StateFile.remove(StateFile.countdown)
        }
    }

    // MARK: - The Mac sleeping

    /// A countdown is held while the Mac sleeps and starts again from the beginning when it wakes, so
    /// apps never close as the lid opens. Holding it matters as well as starting
    /// again: a sleeping Mac wakes briefly by itself with the screen off, and a countdown left running
    /// could end then.
    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.countdownTask?.cancel() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartAfterSleep() }
        }
    }

    private func restartAfterSleep() {
        guard isShowing else { return }
        logger.notice("Update now: the Mac slept during the countdown; starting again")
        closeDialog()
        // Not as if the user had just chosen it: a key pressed as the Mac wakes can't proceed.
        start(userInitiated: false)
    }

    // MARK: - Ending the countdown

    private func closeDialog() {
        countdownTask?.cancel()
        model = nil
        windows.close(.update)
    }

    /// The run is on disk: the countdown's record goes, and the run itself holds AutoUpdate open.
    func runDidStart() {
        endCountdown()
    }

    /// Nothing is left of the countdown: no record on disk, no hold on AutoUpdate, and Update now is
    /// available again unless a run is under way.
    private func endCountdown() {
        StateFile.remove(StateFile.countdown)
        watcher.isCountdownShowing = false
        isProceeding = false
    }

    /// Stops the countdown and opens Defer: Cancel in the dialog, or Defer… chosen while it is open.
    func cancel() {
        guard isShowing else { return }
        logger.info("Update now cancelled")
        closeDialog()
        endCountdown()
        onCancel?()
    }

    private func proceed() {
        guard let model else { return }
        logger.info("Update now: proceed")
        closeDialog()
        isProceeding = true
        Task { [weak self] in
            await self?.runner.proceed(with: model)
            // Ended once the run is on disk (`runDidStart`), or here if there was nothing to install.
            self?.endCountdown()
        }
    }
}
