import AppKit

extension NSWorkspace.OpenConfiguration {
    static func with(activates: Bool, hides: Bool = false,
                     addsToRecentItems: Bool = true) -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.hides = hides
        configuration.addsToRecentItems = addsToRecentItems
        return configuration
    }
}

extension NSWorkspace {
    /// Opens the app at `url`, or brings it forward if it is running, without waiting for it.
    func openApplication(at url: URL, activates: Bool, addsToRecentItems: Bool = true) {
        openApplication(at: url, configuration: .with(activates: activates, addsToRecentItems: addsToRecentItems),
                        completionHandler: nil)
    }
}
