import AppKit
import CoreAudio

/// Whether an app's open documents are all saved.
enum DocumentState {
    case allSaved
    case unsaved
    /// The app didn't answer (no permission yet, or busy, such as Excel while a cell is being edited).
    case unknown
}

/// Whether an Office app can be closed for an update without losing anything.
enum OfficeChecks {
    /// Teams' processes, including its helpers, all have bundle IDs starting with this.
    private static let teamsBundlePrefix = "com.microsoft.teams"
    /// How long an app has to answer the AppleScript question.
    private static let appleScriptTimeout = 10
    /// When osascript is stopped if it still hasn't returned: after the AppleScript timeout has had
    /// time to end it on its own.
    private static let osascriptTimeout: TimeInterval = 20

    /// Why `app` must stay open, or nil if it is safe to close: Teams while it is on the microphone;
    /// Word, Excel or PowerPoint with unsaved documents or not answering. Other apps are always safe.
    static func reasonToKeepOpen(_ app: OfficeApp) async -> KeptReason? {
        if app.isTeams {
            return microphoneInUse(byBundlePrefix: teamsBundlePrefix) ? .microphone : nil
        }
        switch await documentState(of: app) {
        case .allSaved: return nil
        case .unsaved: return .unsaved
        case .unknown: return .uncheckable
        }
    }

    /// Asks a running app whether every open document is saved. Callers check first that it is running:
    /// asking an app that isn't would open it.
    /// osascript runs as a separate process, so an app that hangs can't hold up this one, and is
    /// stopped if the app doesn't answer.
    static func documentState(of app: OfficeApp) async -> DocumentState {
        guard let documentClass = app.documentClass else { return .allSaved }
        let script = """
            with timeout of \(appleScriptTimeout) seconds
                tell application id "\(app.bundleID)" to get saved of every \(documentClass)
            end timeout
            """
        let result = await Subprocess.run("/usr/bin/osascript", arguments: ["-e", script], timeout: osascriptTimeout,
                                          qos: .userInitiated)
        guard let result, result.status == 0 else { return .unknown }
        let output = String(data: result.output, encoding: .utf8) ?? ""
        return output.contains("false") ? .unsaved : .allSaved
    }

    /// Whether any process whose bundle ID starts with `prefix` is recording from a microphone right now.
    /// Microphone use by other apps (Zoom and the like) doesn't count.
    static func microphoneInUse(byBundlePrefix prefix: String) -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = propertyAddress(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        for process in processes {
            var input: UInt32 = 0
            var inputSize = UInt32(MemoryLayout<UInt32>.size)
            var inputAddress = propertyAddress(kAudioProcessPropertyIsRunningInput)
            guard AudioObjectGetPropertyData(process, &inputAddress, 0, nil, &inputSize, &input) == noErr,
                  input != 0 else { continue }
            var bundleID: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var bundleAddress = propertyAddress(kAudioProcessPropertyBundleID)
            guard AudioObjectGetPropertyData(process, &bundleAddress, 0, nil, &bundleSize, &bundleID) == noErr,
                  let id = bundleID?.takeRetainedValue() as String? else { continue }
            if id.lowercased().hasPrefix(prefix.lowercased()) { return true }
        }
        return false
    }

    private static func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
