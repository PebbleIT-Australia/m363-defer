import Foundation

/// Records that must survive a restart of this app at any moment,
/// even an abrupt one. Each is its own file in ~/Library/Application Support/M363-Defer, readable only
/// by this user, written to disk in full at every step and removed as soon as its stage ends, so
/// nothing is left over for the next update.
enum StateFile {
    static let updateRun = "update-run.json"
    static let countdown = "countdown.json"
    static let installLog = "msupdate-install.log"

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("M363-Defer", isDirectory: true)
    }

    private static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// Creates the folder (readable only by this user) if needed and returns the file's URL.
    static func prepare(_ name: String) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return url(name)
    }

    /// Writes the whole record and flushes it to the disk before returning.
    static func write<T: Encodable>(_ value: T, to name: String) {
        let target = prepare(name)
        do {
            let data = try JSONEncoder().encode(value)
            let temporary = folder.appendingPathComponent(".\(name).writing")
            FileManager.default.createFile(atPath: temporary.path, contents: nil,
                                           attributes: [.posixPermissions: 0o600])
            let handle = try FileHandle(forWritingTo: temporary)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            // Replaced in one step, so a reader finds the old record or the new one, never half of one.
            if rename(temporary.path, target.path) != 0 {
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            logger.error("Saving \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    static func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func remove(_ name: String) {
        try? FileManager.default.removeItem(at: url(name))
    }
}
