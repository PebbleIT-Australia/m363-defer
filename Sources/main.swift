import AppKit

/// Only one copy runs. A copy started while another is running, such as a second copy of the app kept
/// elsewhere on the Mac, asks the one already running to open and then quits. The running copy
/// responds as it does whenever it is opened again (`applicationShouldHandleReopen`). Returns whether
/// there was one to hand over to.
@MainActor
private func handOverToRunningCopy() -> Bool {
    let ownPID = ProcessInfo.processInfo.processIdentifier
    guard let bundleID = Bundle.main.bundleIdentifier,
          let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
              .first(where: { $0.processIdentifier != ownPID && !$0.isTerminated }),
          let runningURL = running.bundleURL
    else { return false }
    logger.notice("Already running from \(runningURL.path); handing over to it")
    // Waited for because quitting first could lose the request. The completion handler runs on
    // another queue, so blocking the main thread here can't hold it up.
    let handedOver = DispatchSemaphore(value: 0)
    NSWorkspace.shared.openApplication(at: runningURL, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
        handedOver.signal()
    }
    _ = handedOver.wait(timeout: .now() + 10)
    return true
}

// Before anything is set up, so a second copy never shows an M or touches the saved state.
if handOverToRunningCopy() { exit(0) }

let app = NSApplication.shared
// Kept here because NSApplication doesn't keep its delegate alive.
let delegate = AppDelegate()
app.delegate = delegate
app.run()
