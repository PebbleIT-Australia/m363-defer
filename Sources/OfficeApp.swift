import AppKit

/// The Microsoft apps Update now closes and reopens, with AutoUpdate's ID for each.
struct OfficeApp: Identifiable, Sendable, Hashable {
    let name: String
    let bundleID: String
    let autoUpdateID: String
    /// The AppleScript class of its documents, for apps that can say whether each one is saved.
    let documentClass: String?

    var id: String { bundleID }

    static let all: [OfficeApp] = [
        OfficeApp(name: "Word", bundleID: "com.microsoft.Word", autoUpdateID: "MSWD2019", documentClass: "document"),
        OfficeApp(name: "Excel", bundleID: "com.microsoft.Excel", autoUpdateID: "XCEL2019", documentClass: "workbook"),
        OfficeApp(name: "PowerPoint", bundleID: "com.microsoft.Powerpoint", autoUpdateID: "PPT32019",
                  documentClass: "presentation"),
        OfficeApp(name: "Outlook", bundleID: "com.microsoft.Outlook", autoUpdateID: "OPIM2019", documentClass: nil),
        OfficeApp(name: "OneNote", bundleID: "com.microsoft.onenote.mac", autoUpdateID: "ONMC2019", documentClass: nil),
        OfficeApp(name: "OneDrive", bundleID: "com.microsoft.OneDrive", autoUpdateID: "ONDR18", documentClass: nil),
        OfficeApp(name: "Teams", bundleID: "com.microsoft.teams2", autoUpdateID: "TEAMS21", documentClass: nil),
    ]

    /// Word, Excel, PowerPoint, Outlook and OneNote: the apps that share one Office build.
    static let suite = Array(all.prefix(5))

    static let teams = OfficeApp(bundleID: "com.microsoft.teams2")!

    var isTeams: Bool { bundleID == Self.teams.bundleID }

    // MARK: - Builds

    /// When this Mac installed a release, by its build ("16.115.2 (26112215)" → 26112215): the time
    /// the last Office app on that build was written by Microsoft's installer. Nil if none is on it.
    static func installedDate(ofRelease version: String) -> Date? {
        guard let build = version.firstMatch(of: /\((\d+)\)/).map({ String($0.1) }) else { return nil }
        return installedDate(ofBuild: build)
    }

    /// The same for a build ("16.115.26112915" or "26112915").
    static func installedDate(ofBuild build: String) -> Date? {
        let number = build.split(separator: ".").last.map(String.init) ?? build
        return suite
            .filter { $0.installedBuild?.hasSuffix(number) == true }
            .compactMap { app in
                app.url.flatMap {
                    try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                }
            }
            .max()
    }

    /// The builds of the five suite apps, joined, to detect any change.
    static var buildSignature: String { buildSignature(of: suite) }

    /// The builds of `apps`, joined, to detect any change.
    static func buildSignature(of apps: [OfficeApp]) -> String {
        apps.map { $0.installedBuild ?? "-" }.joined(separator: ",")
    }

    /// The newest Office build on this Mac ("16.115.26112915"), from Word, Excel, PowerPoint, Outlook
    /// and OneNote.
    static var currentBuild: String? {
        suite.compactMap(\.installedBuild)
            .max { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    /// The installed build, read fresh from disk each time (Bundle caches it).
    var installedBuild: String? {
        guard let url,
              let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        else { return nil }
        return info["CFBundleVersion"] as? String
    }

    // MARK: - On this Mac

    @MainActor
    var runningApplication: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
}

extension OfficeApp {
    /// The app with this bundle ID, if it is one of `all`.
    init?(bundleID: String) {
        guard let app = Self.all.first(where: { $0.bundleID == bundleID }) else { return nil }
        self = app
    }
}
