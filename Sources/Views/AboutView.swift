import SwiftUI

/// About: icon, name and version, links, support, and Pebble IT's other Mac apps.
struct AboutView: View {
    let onWelcome: () -> Void
    let onHelp: () -> Void
    let onLicense: () -> Void
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    private var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            AppIcon(size: 96)
                .padding(.bottom, 10)
            Text("M363-Defer").font(.windowTitle)
            Text("Version \(version) Build \(build)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            GitHubLink()
                .padding(.top, 14)
            PebbleITLink()
                .padding(.top, 14)
            HStack(spacing: 10) {
                Button("Welcome", action: onWelcome)
                Button("Help", action: onHelp)
                Button("MIT License", action: onLicense)
            }
            .padding(.top, 16)

            Text("""
                M363-Defer can start and stop M365 applications, and hides or closes the AutoUpdate window when \
                it opens on its own, but does not change your underlying configuration in any way. Removing \
                M363-Defer will \
                result in your M365 applications and AutoUpdate behaving in the same manner as before \
                installation.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            VStack(spacing: 4) {
                Text("""
                    There is no commercial support for M363-Defer. If you have a genuine problem on a Mac \
                    with Apple silicon running macOS 15 or later, email us and we'll try to help when we can.
                    """)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link(Links.supportEmail, destination: Links.supportURL)
                    .help("Write an email to \(Links.supportEmail)")
                    .focusable(false)
            }
            .font(.callout)
            .multilineTextAlignment(.center)
            .padding(.top, 10)

            Divider().padding(.vertical, 18)

            Text("Other Pebble IT apps for Mac").font(.headline)
                .padding(.bottom, 6)
            ProductTable()
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .frame(width: 460)
        .focusEffectDisabled()
    }
}

/// GitHub's logo and the repository's full address, one link that opens in the browser.
private struct GitHubLink: View {
    var body: some View {
        Link(destination: Links.github) {
            HStack(spacing: 8) {
                // A template image: black in light mode, white in dark.
                Image("GitHubMark")
                    .resizable()
                    .frame(width: 20, height: 20)
                    .foregroundStyle(Color.primary)
                Text(Links.github.absoluteString)
            }
        }
        .pointerStyle(.link)
        .help(Links.github.absoluteString)
        .accessibilityLabel("M363-Defer on GitHub")
        .focusable(false)
    }
}

/// Pebble IT's logo, with a version for each of light and dark mode, opening its website.
private struct PebbleITLink: View {
    var body: some View {
        Link(destination: Links.pebbleIT) {
            Image("PebbleITLogo")
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(height: 36)
        }
        .pointerStyle(.link)
        .help(Links.pebbleIT.absoluteString)
        .accessibilityLabel("Pebble IT website")
        .focusable(false)
    }
}

/// Pebble IT's other apps as a table: icon and name, Website, App Store. A place is left empty where an
/// app has no website or isn't on the App Store, so each kind of button lines up.
private struct ProductTable: View {
    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 9) {
            ForEach(Links.products) { product in
                if product.id != Links.products.first?.id { Divider() }
                GridRow {
                    HStack(spacing: 10) {
                        Image(product.imageName)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 42, height: 42)
                        Text(product.name).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let website = product.website {
                        WebsiteButton(url: website, productName: product.name)
                    } else {
                        emptyCell
                    }
                    if let appStore = product.appStore {
                        AppStoreBadge(url: appStore, productName: product.name)
                    } else {
                        emptyCell
                    }
                }
            }
        }
    }

    private var emptyCell: some View {
        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
    }
}
