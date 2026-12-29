import Foundation

/// One Update now, remembered on disk so a restart of this app at any point carries on where the one
/// before left off: each stage is saved before it starts and each step as it happens.
struct UpdateRun: Codable, Equatable {
    enum Stage: String, Codable {
        /// Closing the apps in `toClose`, each recorded in `closedApps` as it goes.
        case closing
        /// msupdate installing `installIDs`; `installPID` is its process while it runs.
        case installing
        /// Reopening the apps it closed, one at a time; then done.
        case reopening
    }
    var stage = Stage.closing
    var startedAt = Date()
    /// Apps to close for the install, by bundle ID.
    var toClose: [String] = []
    /// The AutoUpdate IDs to install.
    var installIDs: [String] = []
    /// The msupdate install under way, so a restart waits for it instead of starting another.
    var installPID: Int32?
    /// When an app was last reopened: each waits 5 seconds after the one before.
    var lastReopenedAt: Date?
    /// Apps this app closed for the install, by bundle ID. Only these, and those in `retried`, are ever
    /// reopened.
    var closedApps: [String] = []
    /// Apps left open (unsaved documents, not checkable, or Teams on the microphone).
    var keptOpen: [String] = []
    /// Each app's build before the update, by bundle ID.
    var buildsBefore: [String: String] = [:]
    /// When each app's new build was first seen.
    var updatedAt: [String: Date] = [:]
    /// Apps with nothing more to do: reopened, already open again, or quit by the user and so left closed.
    var reopened: [String] = []
    /// msupdate has finished installing.
    var isInstallFinished = false
    var installFinishedAt: Date?
    /// Apps left open whose update was installed later, once they were safe to close, by bundle ID.
    var retried: [String] = []
    /// When each of those later installs finished.
    var retryFinishedAt: [String: Date] = [:]
    /// AutoUpdate has been shown for the updates of apps left open; it is not opened again if the user
    /// quits it.
    var hasShownForKeptOpen = false
    /// Which round of installs this is. After each, AutoUpdate is asked again: it
    /// lists the updates it held back until it had updated itself, and newer ones, so a Mac left for
    /// weeks may need several rounds.
    var installRound = 1
    /// The build of each update's app, or of AutoUpdate itself, when this round's install started, by
    /// AutoUpdate ID. Once AutoUpdate's own build has changed, its update is in place even if msupdate
    /// goes on waiting. An update still listed after the round is tried again only if its app's build
    /// changed, which makes it a newer update rather than one that didn't install.
    var roundStartBuilds: [String: String] = [:]

    /// The names on disk, kept as they were first written so a saved run always decodes.
    enum CodingKeys: String, CodingKey {
        case stage
        case startedAt = "started"
        case toClose, installIDs, installPID
        case lastReopenedAt = "lastReopen"
        case closedApps = "closedByUs"
        case keptOpen, buildsBefore, updatedAt, reopened
        case isInstallFinished = "installFinished"
        case installFinishedAt, retried, retryFinishedAt
        case hasShownForKeptOpen = "shownForKeptOpen"
        case installRound, roundStartBuilds
    }

    init() {}

    // Fields are optional on disk so a run saved by another version still decodes.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stage = try c.decodeIfPresent(Stage.self, forKey: .stage) ?? .closing
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt) ?? Date()
        toClose = try c.decodeIfPresent([String].self, forKey: .toClose) ?? []
        installIDs = try c.decodeIfPresent([String].self, forKey: .installIDs) ?? []
        installPID = try c.decodeIfPresent(Int32.self, forKey: .installPID)
        lastReopenedAt = try c.decodeIfPresent(Date.self, forKey: .lastReopenedAt)
        closedApps = try c.decodeIfPresent([String].self, forKey: .closedApps) ?? []
        keptOpen = try c.decodeIfPresent([String].self, forKey: .keptOpen) ?? []
        buildsBefore = try c.decodeIfPresent([String: String].self, forKey: .buildsBefore) ?? [:]
        updatedAt = try c.decodeIfPresent([String: Date].self, forKey: .updatedAt) ?? [:]
        reopened = try c.decodeIfPresent([String].self, forKey: .reopened) ?? []
        isInstallFinished = try c.decodeIfPresent(Bool.self, forKey: .isInstallFinished) ?? false
        installFinishedAt = try c.decodeIfPresent(Date.self, forKey: .installFinishedAt)
        retried = try c.decodeIfPresent([String].self, forKey: .retried) ?? []
        retryFinishedAt = try c.decodeIfPresent([String: Date].self, forKey: .retryFinishedAt) ?? [:]
        hasShownForKeptOpen = try c.decodeIfPresent(Bool.self, forKey: .hasShownForKeptOpen) ?? false
        installRound = try c.decodeIfPresent(Int.self, forKey: .installRound) ?? 1
        roundStartBuilds = try c.decodeIfPresent([String: String].self, forKey: .roundStartBuilds) ?? [:]
    }
}
