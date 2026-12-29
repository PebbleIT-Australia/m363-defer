import SwiftUI

/// Details: Microsoft's latest M365 for Mac release, what is waiting here, and the 3 before.
struct DetailsView: View {
    @ObservedObject var state: AppState
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let latest = state.releases.first {
                section("Latest M365 for Mac update") {
                    row("Released", "\(latest.date) (US time)")
                    // When this Mac installed the update it has now; blank until it has the latest.
                    row("Installed", state.latestInstalledDate()
                        .map { $0.formatted(date: .long, time: .shortened) } ?? "")
                    row("Version", latest.version)
                    row("Products", latest.productsText, lines: 2)
                }
            } else if state.releasesFailed {
                Text("Microsoft's update history page could not be read.")
            } else {
                ProgressView().controlSize(.small)
            }

            if state.isAutoUpdateRunning || state.hasUpdatesWaiting {
                section("Waiting on this Mac") {
                    if state.pendingCheck == .checking || state.pendingCheck == .notRun {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(state.waitingProducts.joined(separator: ", "))
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }

            if state.releases.count > 1 {
                section("Previous 3 updates") {
                    let previous = state.releases.dropFirst().prefix(AppState.shownReleaseCount - 1)
                    ForEach(Array(previous.enumerated()), id: \.element.id) { index, release in
                        if index > 0 { Divider() }
                        // The date and version share the first line; products and the install date each
                        // have a line of their own across the whole width.
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 16) {
                                Text(release.date)
                                Spacer(minLength: 0)
                                Text(release.version)
                            }
                            Text(release.productsText)
                                .foregroundStyle(.secondary)
                                .font(.callout)
                            // Carried down from "Latest" when a newer release arrives.
                            if let installed = state.installedDate(of: release) {
                                Text("Installed \(installed.formatted(date: .long, time: .shortened))")
                                    .foregroundStyle(.secondary)
                                    .font(.callout)
                            }
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }

            HStack {
                ExternalLink("Update history for M365 for Mac", destination: ReleaseHistory.pageURL)
                    .font(.callout)
                Spacer()
                Button("Close", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, alignment: .leading)
        .task { await state.refreshReleases() }
        .focusEffectDisabled()
    }

    private func row(_ label: String, _ value: String, lines: Int = 1) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).fixedSize()
            Text(value)
                .lineLimit(lines)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .layoutPriority(1)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            GroupBox {
                VStack(alignment: .leading, spacing: 8) { content() }
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
