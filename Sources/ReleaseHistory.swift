import Foundation

/// One row of Microsoft's "Update history for Office for Mac" table.
struct Release: Codable, Equatable, Identifiable, Sendable {
    /// As the page gives it: a US date with no time, such as "November 24, 2026".
    let date: String
    /// Such as "16.115.2 (26112215)".
    let version: String
    /// The apps that have update packages in that release.
    let products: [String]

    var id: String { "\(date) \(version)" }
    /// The build as Office's apps and installers name it, such as "16.115.26112215" for "16.115.2
    /// (26112215)". The number alone isn't enough: AutoUpdate's own updater can share it.
    var build: String? {
        guard let match = version.firstMatch(of: /^(\d+)\.(\d+)[^(]*\((\d+)\)/) else { return nil }
        return "\(match.1).\(match.2).\(match.3)"
    }
    var productsText: String { products.joined(separator: ", ") }
}

enum ReleaseHistory {
    /// The most table rows read from the page.
    private static let maxRows = 8

    static let pageURL = URL(string: "https://learn.microsoft.com/en-us/officeupdates/update-history-office-for-mac")!

    /// Keeps nothing between reads: no cookies, so Microsoft's site can't tell one read from the next by
    /// them, and no cache.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    static func fetch() async throws -> [Release] {
        let request = URLRequest(url: pageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8)
        else { throw URLError(.badServerResponse) }
        let releases = parse(html)
        guard !releases.isEmpty else { throw URLError(.cannotParseResponse) }
        return releases
    }

    /// Reads the first rows of the "Release history for Office for Mac" table: release date,
    /// version, install packages, update packages (the products).
    private static func parse(_ html: String) -> [Release] {
        guard let anchor = html.range(of: "id=\"release-history-for-office-for-mac\"")
                ?? html.range(of: "Release history for Office for Mac"),
              let start = html.range(of: "<tbody>", range: anchor.upperBound..<html.endIndex),
              let end = html.range(of: "</tbody>", range: start.upperBound..<html.endIndex)
        else { return [] }
        let body = String(html[start.upperBound..<end.lowerBound])
        var releases: [Release] = []
        for row in captures(#"<tr[^>]*>(.*?)</tr>"#, in: body) {
            let cells = captures(#"<td[^>]*>(.*?)</td>"#, in: row).map(plainText)
            guard cells.count >= 2, !cells[0].isEmpty, !cells[1].isEmpty else { continue }
            let products = cells.count >= 4
                ? cells[3].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                : []
            releases.append(Release(date: cells[0], version: cells[1], products: products))
            if releases.count == maxRows { break }
        }
        return releases
    }

    private static func captures(_ pattern: String, in text: String) -> [String] {
        let options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 1)) }
    }

    private static func plainText(_ cell: String) -> String {
        var text = cell.replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = [("&nbsp;", " "), ("&#39;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
