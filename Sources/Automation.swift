import AppKit
import CoreServices

/// Whether macOS lets this app ask an Office app about its documents (Privacy & Security → Automation).
enum AutomationStatus {
    case allowed, denied, notAsked, notInstalled
}

enum Automation {
    /// How long an app opened out of sight has to finish launching before macOS is asked anyway.
    private static let launchTimeout: TimeInterval = 60

    /// The apps Update now asks about unsaved documents: Word, Excel and PowerPoint.
    static var documentApps: [OfficeApp] { OfficeApp.all.filter { $0.documentClass != nil } }

    /// What macOS says for `app`. With `ask`, macOS shows its prompt if the user hasn't answered yet.
    /// macOS can only answer while the app is running; nil if it isn't.
    static func status(of app: OfficeApp, ask: Bool) async -> AutomationStatus? {
        let bundleID = app.bundleID
        let result: OSStatus = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                // The same kind of event Update now sends: "get saved of every document".
                let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
                let status = AEDeterminePermissionToAutomateTarget(
                    target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), ask)
                continuation.resume(returning: status)
            }
        }
        switch result {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default:
            logger.info("Automation for \(app.name, privacy: .public): \(result)")
            return nil
        }
    }

    /// Asks macOS for permission to talk to `app`. An app that isn't running is opened out of sight so
    /// macOS can ask, then closed again.
    @MainActor
    static func request(_ app: OfficeApp) async -> AutomationStatus {
        guard let url = app.url else { return .notInstalled }
        var openedHere: NSRunningApplication?
        if app.runningApplication == nil {
            let configuration = NSWorkspace.OpenConfiguration.with(activates: false, hides: true,
                                                                   addsToRecentItems: false)
            openedHere = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            let deadline = Date().addingTimeInterval(launchTimeout)
            while openedHere?.isFinishedLaunching == false, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        let status = await self.status(of: app, ask: true) ?? .notAsked
        remember(status, for: app)
        if let openedHere, !openedHere.isTerminated {
            openedHere.terminate()
            logger.info("Automation: closed \(app.name, privacy: .public) again")
        }
        logger.info("Automation: \(app.name, privacy: .public) \(String(describing: status), privacy: .public)")
        return status
    }

    /// The last answer macOS gave for each app, kept because macOS only answers while the app runs.
    static func remembered(_ app: OfficeApp) -> AutomationStatus? {
        switch UserDefaults.standard.string(forKey: DefaultsKey.automation(app.bundleID)) {
        case "allowed": .allowed
        case "denied": .denied
        default: nil
        }
    }

    static func remember(_ status: AutomationStatus, for app: OfficeApp) {
        let key = DefaultsKey.automation(app.bundleID)
        switch status {
        case .allowed: UserDefaults.standard.set("allowed", forKey: key)
        case .denied: UserDefaults.standard.set("denied", forKey: key)
        case .notAsked: UserDefaults.standard.removeObject(forKey: key)
        case .notInstalled: break
        }
    }

    static let settingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
}
