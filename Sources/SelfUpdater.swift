import AppKit
import Sparkle

/// M363-Defer's own updates, through Sparkle. A scheduled check never opens a
/// window: the menu offers the update instead. Installing restarts the app, and an Update now under
/// way, or its countdown, carries on from disk.
@MainActor
final class SelfUpdater: NSObject, ObservableObject {
    private var controller: SPUStandardUpdaterController!
    /// The version a scheduled check found, until its update session ends.
    @Published private(set) var foundVersion: String?
    /// Check for M363-Defer updates automatically (Settings), kept by Sparkle in the app's defaults.
    @Published var automaticChecks: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = automaticChecks }
    }

    override init() {
        // Replaced by Sparkle's own setting once it starts.
        automaticChecks = true
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self,
                                                  userDriverDelegate: self)
        controller.startUpdater()
        automaticChecks = controller.updater.automaticallyChecksForUpdates
    }

    /// The menu item's title: Install M363-Defer 1.1… once one is found.
    var menuTitle: String {
        foundVersion.map { "Install M363-Defer \($0)…" } ?? "Check for M363-Defer Updates…"
    }

    var canCheck: Bool { controller.updater.canCheckForUpdates }

    /// The menu item: checks now, or shows the update already found, in Sparkle's window.
    func checkNow() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }
}

extension SelfUpdater: SPUUpdaterDelegate {
    /// The feed is SUFeedURL in Info.plist. It is given to Sparkle here because Sparkle on its own
    /// prefers a SUFeedURL in the app's defaults, where anything could have set it.
    func feedURLString(for updater: SPUUpdater) -> String? {
        return Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
    }
}

extension SelfUpdater: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A scheduled check never opens Sparkle's window; the menu shows the update instead.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                              andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        logger.notice("M363-Defer update \(update.displayVersionString, privacy: .public) found")
        foundVersion = update.displayVersionString
    }

    func standardUserDriverWillFinishUpdateSession() {
        foundVersion = nil
    }
}
