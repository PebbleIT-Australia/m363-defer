/// The app's keys in UserDefaults. The strings are what is stored, so changing one loses that value.
enum DefaultsKey {
    // Settings
    static let autoHide = "autoHide"
    static let alertColor = "alertColour"
    static let countdownMinutes = "countdownMinutes"
    static let quitsAutoUpdateOnLaunch = "quitAutoUpdate"

    // State
    static let deferUntil = "deferUntil"
    static let releases = "releases"
    static let installedDates = "installedDates"
    static let launchedBefore = "launchedBefore"
    static let loginItemPath = "loginItemPath"
    /// The AutoUpdate process the user chose Show for.
    static let shownPID = "shownPID"
    /// Every update the user has been shown.
    static let shownVersions = "shownVersions"

    /// The last answer macOS gave about automating the app with this bundle ID.
    static func automation(_ bundleID: String) -> String { "automation." + bundleID }

    /// AppKit's own key for where a status item with this autosave name sits in the menu bar.
    static func statusItemPosition(_ autosaveName: String) -> String {
        "NSStatusItem Preferred Position \(autosaveName)"
    }
}
