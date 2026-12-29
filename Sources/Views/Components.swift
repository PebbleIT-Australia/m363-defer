import AppKit
import SwiftUI

// Layout follows standard Mac conventions: 20-point margins, grouped boxes with label/value rows,
// secondary text for supporting information, and buttons at the bottom right with the default last.

extension Font {
    /// A window's own title, under or beside the app's icon.
    static let windowTitle = Font.system(size: 17, weight: .bold)
    /// The M as it looks in the menu bar.
    static let menuBarM = Font.system(size: 15, weight: .heavy)
}

/// Text shown in more than one window.
enum SharedText {
    static let whatItDoes = """
        Microsoft AutoUpdate checks for M365 updates and opens its window whenever \
        it finds one. M363-Defer keeps that window out of your way and shows a gold M in the \
        menu bar instead, so you decide when to update.
        """
}

/// The app's icon.
struct AppIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// A link that opens in the browser, marked with the square-and-arrow symbol.
struct ExternalLink: View {
    let title: String
    let destination: URL

    init(_ title: String, destination: URL) {
        self.title = title
        self.destination = destination
    }

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "arrow.up.forward.square")
                    .imageScale(.small)
            }
        }
        .help(destination.absoluteString)
        .focusable(false)
    }
}

/// Buttons along the bottom right.
struct DialogButtons<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            Spacer()
            content
        }
    }
}

/// A settings row: its title on the left and an on/off switch on the right.
struct SettingSwitch: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        LabeledContent(title) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
        }
    }
}

/// The height of the App Store badge and the Website button beside it.
private let productButtonHeight: CGFloat = 30

/// Apple's "Download on the Mac App Store" badge, unaltered.
struct AppStoreBadge: View {
    let url: URL
    let productName: String

    var body: some View {
        Button { Links.openInAppStore(url) } label: {
            Image("MacAppStoreBadge")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: productButtonHeight)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .accessibilityLabel("Download \(productName) on the Mac App Store")
    }
}

/// A blue-tinted Website button with a globe, the same height as the badge, that opens an app's site in
/// the browser. The address shows when the pointer rests on it.
struct WebsiteButton: View {
    let url: URL
    let productName: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                Text("Website").fontWeight(.semibold)
            }
            .foregroundStyle(colorScheme == .dark ? Self.lightBlue : Self.darkBlue)
            .padding(.horizontal, 12)
            .frame(height: productButtonHeight)
            .background((colorScheme == .dark ? Self.darkFill : Self.lightFill).opacity(isHovering ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 7))
        }
        .pointerStyle(.link)
        .onHover { isHovering = $0 }
        .help(url.absoluteString)
        .accessibilityLabel("\(productName) website")
        .focusable(false)
    }

    private static let darkBlue = Color(red: 0.04, green: 0.31, blue: 0.56)
    private static let lightBlue = Color(red: 0.66, green: 0.82, blue: 1)
    private static let lightFill = Color(red: 0.86, green: 0.91, blue: 0.97)
    private static let darkFill = Color(red: 0.11, green: 0.23, blue: 0.35)
}
