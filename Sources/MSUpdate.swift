import Foundation

/// One update msupdate says is waiting.
struct PendingUpdate: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let version: String?

    var label: String { version.map { "\(name) \($0)" } ?? name }
    /// Identifies this update across launches, such as "MSWD2019 16.115.2".
    var key: String { version.map { "\(id) \($0)" } ?? id }
}

/// Microsoft's own command-line tool for AutoUpdate, which lists what is waiting and installs it.
enum MSUpdate {
    static let autoUpdateID = "MSau04"
    static let toolPath =
        "/Library/Application Support/Microsoft/MAU2.0/Microsoft AutoUpdate.app/Contents/MacOS/msupdate"
    /// How long msupdate may take to say what is waiting.
    private static let listTimeout: TimeInterval = 120
    /// How long msupdate's own --wait lets an install run before it returns.
    private static let installWait: TimeInterval = 3600
    /// When an install is stopped if msupdate still hasn't returned: twice its own wait.
    private static let installTimeout: TimeInterval = 7200

    /// AutoUpdate's application IDs, in the order they are listed.
    private static let names: [(id: String, name: String)] = [
        ("MSWD2019", "Word"), ("XCEL2019", "Excel"), ("PPT32019", "PowerPoint"),
        ("OPIM2019", "Outlook"), ("ONMC2019", "OneNote"), ("TEAMS21", "Teams"),
        ("ONDR18", "OneDrive"), ("WDAV00", "Defender"), ("EDGE01", "Edge"),
        ("IMCP01", "Company Portal"), ("MSRD10", "Windows App"), ("OLIC02", "M365 Licensing"),
        ("MSau04", "AutoUpdate"),
    ]

    /// What is waiting, or nil if msupdate is missing or gave no answer.
    static func list() async -> [PendingUpdate]? {
        guard FileManager.default.isExecutableFile(atPath: toolPath) else { return nil }
        let result = await Subprocess.run(toolPath, arguments: ["--list", "--format", "plist"], timeout: listTimeout)
        return result.flatMap { parse($0.output) }
    }

    /// Whether `id` looks like one of AutoUpdate's application IDs, such as "MSWD2019". The IDs to
    /// install are read back from disk after a restart, so anything msupdate could take for an option
    /// is refused.
    private static func isValidID(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]*/) != nil
    }

    /// Installs the given updates by AutoUpdate ID and returns when msupdate finishes: true if it ended
    /// on its own, false if there was nothing to install, it couldn't be started, or it was stopped
    /// after `installTimeout`. `onStart` gets
    /// msupdate's process ID. Its output goes to a file, not to this app, so msupdate carries on and
    /// finishes the install even if this app restarts in the meantime.
    static func install(ids: [String], onStart: @escaping @Sendable (Int32) -> Void) async -> Bool {
        let ids = ids.filter(isValidID)
        guard !ids.isEmpty else { return false }
        let logURL = StateFile.prepare(StateFile.installLog)
        FileManager.default.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let log = try? FileHandle(forWritingTo: logURL)
        // --wait makes msupdate return only once the install is done, waiting up to `installWait` for
        // it; `installTimeout` is a backstop in case it never returns.
        let arguments = ["--install", "--wait", String(Int(installWait)), "--apps"] + ids
        let result = await Subprocess.run(toolPath, arguments: arguments, timeout: installTimeout,
                                          outputFile: log ?? FileHandle.nullDevice, onStart: onStart)
        guard let result else { return false }
        try? log?.close()
        let output = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        let tail = output.split(separator: "\n").suffix(6).joined(separator: " | ")
        logger.info("msupdate --install: \(tail, privacy: .public)")
        return result.exitedNormally
    }

    /// Whether `pid` is still an msupdate process (one started before this app restarted).
    static func isInstalling(pid: Int32) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 else { return false }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) } == toolPath
    }

    /// AutoUpdate's own build, read from disk each time: it changes when AutoUpdate updates itself.
    static var autoUpdateBuild: String? {
        let info = URL(fileURLWithPath: toolPath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Info.plist")
        return NSDictionary(contentsOf: info)?["CFBundleVersion"] as? String
    }

    /// The installed build an update applies to, by AutoUpdate ID: AutoUpdate's own, or its app's. Nil for
    /// updates to other Microsoft software.
    static func build(ofID id: String) -> String? {
        id == autoUpdateID ? autoUpdateBuild : OfficeApp.all.first { $0.autoUpdateID == id }?.installedBuild
    }

    static func removeInstallLog() { StateFile.remove(StateFile.installLog) }

    /// msupdate writes progress lines, then a property list keyed by application ID.
    private static func parse(_ data: Data) -> [PendingUpdate]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        // With nothing waiting, msupdate prints this instead of a property list.
        if !text.contains("<?xml"), text.contains("No updates available") { return [] }
        guard let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>", range: start.upperBound..<text.endIndex)
        else { return nil }
        let xml = Data(text[start.lowerBound..<end.upperBound].utf8)
        guard let dict = (try? PropertyListSerialization.propertyList(from: xml, format: nil)) as? [String: Any]
        else { return nil }
        func rank(_ id: String) -> Int { names.firstIndex { $0.id == id } ?? names.count }
        return dict.keys
            .sorted { (rank($0), $0) < (rank($1), $1) }
            .map { id in
                let title = ((dict[id] as? [String: Any])?["Title"] as? String) ?? ""
                let name = names.first { $0.id == id }?.name ?? nameFromTitle(title) ?? id
                return PendingUpdate(id: id, name: name, version: version(in: title))
            }
    }

    /// "Microsoft Word Update 16.115.2 (26112215)" → "16.115.2"
    private static func version(in title: String) -> String? {
        guard let match = title.firstMatch(of: /Update ([0-9][0-9.]*)/) else { return nil }
        return String(match.1)
    }

    /// "Microsoft Word Update 16.115.2 (26112215)" → "Word"
    private static func nameFromTitle(_ title: String) -> String? {
        guard let range = title.range(of: " Update") else { return nil }
        var name = String(title[..<range.lowerBound])
        if name.hasPrefix("Microsoft ") { name.removeFirst("Microsoft ".count) }
        return name.isEmpty ? nil : name
    }
}
