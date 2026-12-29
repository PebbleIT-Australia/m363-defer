import Foundation

/// macOS's record of package installs (/var/log/install.log), which names the build of each Microsoft
/// update it installs, so a release's install date is known after a newer one replaces it.
enum InstallLog {
    private static let path = "/var/log/install.log"

    /// When each build (such as "16.115.26112215") last finished installing. A line counts when it names
    /// the build as what is installed, not as the build an update starts from ("…26112215_to_…").
    static func dates(ofBuilds builds: [String]) -> [String: Date] {
        guard !builds.isEmpty, let data = FileManager.default.contents(atPath: path) else { return [:] }
        let text = String(decoding: data, as: UTF8.self)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ssx"
        var found: [String: Date] = [:]
        for line in text.split(separator: "\n") where line.first?.isNumber == true {
            for build in builds where line.contains(build) && !line.contains(build + "_to_") {
                let parts = line.split(separator: " ", maxSplits: 2)
                guard parts.count == 3, let date = formatter.date(from: "\(parts[0]) \(parts[1])") else { continue }
                if found[build].map({ date > $0 }) ?? true { found[build] = date }
            }
        }
        return found
    }
}
