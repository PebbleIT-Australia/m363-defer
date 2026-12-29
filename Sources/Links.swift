import AppKit

/// Where the About dialog points.
enum Links {
    /// The public GitHub repository, where releases are published.
    static let github = URL(string: "https://github.com/PebbleIT-Australia/m363-defer")!
    static let pebbleIT = URL(string: "https://www.pebbleit.com.au")!
    /// Where people write about a genuine problem. No commercial support.
    static let supportEmail = "m363-defer@pebbleit.com.au"
    static let supportURL = URL(string: "mailto:\(supportEmail)")!

    struct Product: Identifiable {
        let name: String
        let imageName: String
        /// The Mac App Store page, for an app on the store.
        var appStore: URL? = nil
        /// Its own website. About has a column for each, so an app can have both.
        var website: URL? = nil
        var id: String { name }
    }

    static let products = [
        Product(name: "Private Passwords", imageName: "ProductPrivatePasswords",
                appStore: URL(string: "macappstore://apps.apple.com/app/id6834216474"),
                website: URL(string: "https://privatepasswords.com")),
        Product(name: "QwikCal", imageName: "ProductQwikCal",
                appStore: URL(string: "https://apps.apple.com/app/qwikcal/id6821247032")),
        Product(name: "QwikSqueeze", imageName: "ProductQwikSqueeze",
                website: URL(string: "https://qwiksqueeze.pebbleit.com.au")),
    ]

    /// Opens an App Store page in the App Store app itself rather than the browser.
    static func openInAppStore(_ url: URL) {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "macappstore"
        NSWorkspace.shared.open(components?.url ?? url)
    }
}
