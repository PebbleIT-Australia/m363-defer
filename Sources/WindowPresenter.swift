import AppKit
import SwiftUI

/// The app's windows. Each has its own ID, so choosing one that is already open brings it forward.
enum WindowID {
    case update, notice, `defer`, details, about, license, help, welcome, settings
}

/// Opens, places and closes the app's windows and floating panels.
@MainActor
final class WindowPresenter {
    /// When a floating panel takes the keyboard (so its default button answers Enter).
    enum KeyboardPolicy { case never, now, onClick }

    /// Panels at the top of the screen sit this far below the menu bar.
    private static let panelTopMargin: CGFloat = 12
    /// The gap between a window and the one it opens beside.
    private static let besideGap: CGFloat = 16
    /// How far each window opened over another is moved down and across, so both stay visible.
    private static let cascadeStep: CGFloat = 28
    /// When focus is cleared a second time, once SwiftUI has laid out the window.
    private static let focusClearDelay: TimeInterval = 0.15

    private var windows: [WindowID: NSWindow] = [:]
    /// The one-time "became key" watches clearFocus sets, by window.
    private var focusObservers: [ObjectIdentifier: [NSObjectProtocol]] = [:]
    /// The screen floating panels open on: the M's.
    private let panelScreen: () -> NSScreen?

    init(panelScreen: @escaping () -> NSScreen?) {
        self.panelScreen = panelScreen
    }

    func window(_ id: WindowID) -> NSWindow? {
        windows[id]
    }

    func visibleWindow(_ id: WindowID) -> NSWindow? {
        guard let window = windows[id], window.isVisible else { return nil }
        return window
    }

    func close(_ id: WindowID) {
        windows[id]?.close()
        windows[id] = nil
    }

    // MARK: - Windows

    /// A standard window. `plain` gives it no title and lets the content run under the title bar.
    func present<V: View>(_ id: WindowID, title: String, view: V, plain: Bool = false,
                          beside other: NSWindow? = nil) {
        if let window = windows[id], window.isVisible {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let host = makeHost(view)
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable]
        if plain {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
        }
        window.isReleasedWhenClosed = false
        window.setContentSize(host.view.fittingSize)
        window.center()
        if let other { place(window, beside: other) }
        windows[id] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        clearFocus(window)
    }

    /// A floating panel whose buttons work on the first click without taking the keyboard from the
    /// app the user is using. Top center of the M's screen, or centered on it.
    func presentPanel<V: View>(_ id: WindowID, title: String, view: V, closable: Bool, centered: Bool,
                               takesKeyboard: KeyboardPolicy = .never) {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: closable ? [.titled, .closable, .nonactivatingPanel] : [.titled, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        // Alerts carry no title: the message says it.
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        // A panel hides when its app stops being the active one; this one stays up whatever app is in
        // front, or Update now could count down unseen.
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // Never takes the keyboard unless asked: a click on a button works without it.
        panel.becomesKeyOnlyIfNeeded = takesKeyboard == .never
        let host = makeHost(view)
        panel.contentViewController = host
        panel.setContentSize(host.view.fittingSize)
        if let screen = panelScreen() ?? NSScreen.main {
            let area = screen.visibleFrame
            let size = panel.frame.size
            let y = centered ? area.midY - size.height / 2 : area.maxY - size.height - Self.panelTopMargin
            panel.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: y))
        }
        close(id)
        windows[id] = panel
        panel.orderFrontRegardless()
        if takesKeyboard == .now { panel.makeKey() }
        clearFocus(panel)
    }

    private func makeHost<V: View>(_ view: V) -> NSHostingController<V> {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        return host
    }

    /// Puts `window` to the right of `other`, tops level, or to its left if there's no room; failing
    /// both, a step down and across from it, so `other` stays visible.
    private func place(_ window: NSWindow, beside other: NSWindow) {
        let screen = (other.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let size = window.frame.size
        let top = min(other.frame.maxY, screen.maxY)
        var origin = NSPoint(x: other.frame.maxX + Self.besideGap, y: top - size.height)
        if origin.x + size.width > screen.maxX { origin.x = other.frame.minX - Self.besideGap - size.width }
        if origin.x < screen.minX { origin = NSPoint(x: other.frame.minX + 40, y: top - 40 - size.height) }
        // Another window already there (Help, then License): a step down and across from it.
        while windows.values.contains(where: { $0 !== window && $0.isVisible
            && abs($0.frame.minX - origin.x) < 8 && abs($0.frame.maxY - (origin.y + size.height)) < 8 }) {
            origin.x += Self.cascadeStep
            origin.y -= Self.cascadeStep
        }
        origin.y = max(origin.y, screen.minY)
        window.setFrameOrigin(origin)
    }

    // MARK: - Focus

    /// No window opens with anything focused: focus is cleared at once, and again once SwiftUI has
    /// handed it to the first link, button or field as the window is laid out.
    private func clearFocus(_ window: NSWindow) {
        window.initialFirstResponder = nil
        window.makeFirstResponder(nil)
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusClearDelay) { window.makeFirstResponder(nil) }
        // A window opened while another app was in front only becomes key later: clear it then too.
        let id = ObjectIdentifier(window)
        guard focusObservers[id] == nil else { return }
        let center = NotificationCenter.default
        let becameKey = center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) {
            [weak self, weak window] _ in
            MainActor.assumeIsolated {
                window?.makeFirstResponder(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusClearDelay) {
                    window?.makeFirstResponder(nil)
                }
                self?.stopFocusWatch(id)
            }
        }
        // A window closed before it ever became key (a notice panel, say) drops its watch too.
        let willClose = center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.stopFocusWatch(id) }
        }
        focusObservers[id] = [becameKey, willClose]
    }

    private func stopFocusWatch(_ id: ObjectIdentifier) {
        for observer in focusObservers.removeValue(forKey: id) ?? [] {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
