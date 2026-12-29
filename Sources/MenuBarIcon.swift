import AppKit

enum MIcon {
    /// The plain M's ink: resolved as each screen's menu bar draws it, white on a dark menu bar and
    /// black on a light one.
    static let ink = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black
    }

    private static let height: CGFloat = 18
    private static let mSize: CGFloat = 15

    /// The M for the menu bar, drawn in the given color. It is never a template image: macOS dims
    /// template icons on the menu bars of displays that aren't active, and the M stays full strength
    /// on every display.
    static func image(color: NSColor) -> NSImage {
        menuBarImage(width: height) { rect in
            let text = letter("M", size: mSize, color: color)
            let size = text.size()
            text.draw(at: NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2))
        }
    }

    /// The sleeping M for a deferral: the M at the left, a "Z" and a smaller "z" rising to its right.
    static func sleeping(color: NSColor) -> NSImage {
        menuBarImage(width: 26) { _ in
            letter("M", size: mSize, color: color).draw(at: NSPoint(x: 0, y: -1))
            letter("Z", size: 9, color: color).draw(at: NSPoint(x: 15, y: 6))
            letter("z", size: 7, color: color).draw(at: NSPoint(x: 21, y: 10))
        }
    }

    private static func letter(_ text: String, size: CGFloat, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .heavy),
            .foregroundColor: color,
        ])
    }

    private static func menuBarImage(width: CGFloat, draw: @escaping @Sendable (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            draw(rect)
            return true
        }
        image.isTemplate = false
        // Never a cached copy: each screen's menu bar draws it in its own ink.
        image.cacheMode = .never
        image.accessibilityDescription = "M363-Defer"
        return image
    }
}

enum MenuBarPlacement {
    /// Whether the M cannot be seen: behind the notch, to the left of it (where the app menus
    /// cover it), or off the screen.
    @MainActor
    static func isObscured(_ statusItem: NSStatusItem) -> Bool {
        guard statusItem.isVisible, let window = statusItem.button?.window else {
            logger.info("M has no menu bar window")
            return true
        }
        let frame = window.frame
        guard let screen = window.screen ?? NSScreen.screens.first(where: { $0.frame.intersects(frame) }) else {
            logger.info("M is on no screen, frame \(NSStringFromRect(frame), privacy: .public)")
            return true
        }
        if !screen.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) { return true }
        if let right = screen.auxiliaryTopRightArea, screen.auxiliaryTopLeftArea != nil {
            // The notch's right edge: everything left of it is hidden by the notch or the app menus.
            let notchRight = screen.frame.maxX - right.width
            return frame.minX < notchRight - 1
        }
        return false
    }
}
