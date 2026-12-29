import AppKit
import SwiftUI

/// Shown the first time M363-Defer opens: thanks, what it does, and macOS's permission for Update now
/// to ask Word, Excel and PowerPoint about unsaved documents. Continue goes on to Settings.
struct WelcomeView: View {
    @ObservedObject var model: WelcomeModel
    let onContinue: () -> Void

    private static let allowLaterText = """
        To allow it later, turn on M363-Defer's apps in System Settings › Privacy & Security › Automation.
        """
    private static let openedOutOfSightText =
        "Apps that aren't open are opened out of sight while macOS asks, then closed again."

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                AppIcon(size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to M363-Defer").font(.windowTitle)
                    Text("Thank you for downloading M363-Defer.").foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What it does").font(.headline)
                Text(SharedText.whatItDoes)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Permission to check for unsaved documents").font(.headline)
                Text("""
                    Before Update now closes Word, Excel or PowerPoint for an update, it asks the app \
                    whether every document is saved, so nothing unsaved is closed. macOS asks you once \
                    for each app to allow this.
                    """)
                    .fixedSize(horizontal: false, vertical: true)
                GroupBox {
                    VStack(spacing: 8) {
                        ForEach(model.rows) { row in
                            if row.id != model.rows.first?.id { Divider() }
                            HStack {
                                Text(row.app.name)
                                Spacer()
                                statusLabel(row)
                            }
                        }
                    }
                    .padding(6)
                }
                .padding(.top, 4)
                Text(model.anyDenied ? Self.allowLaterText : Self.openedOutOfSightText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("""
                M363-Defer opens when you log in, so it's ready whenever AutoUpdate appears. You can \
                change this in System Settings › General › Login Items.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            DialogButtons {
                if model.anyDenied {
                    Button("Open Privacy & Security") { NSWorkspace.shared.open(Automation.settingsURL) }
                }
                if model.hasAsked || model.nothingToAsk {
                    Button("Continue", action: onContinue)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Not Now", action: onContinue)
                        .disabled(model.asking != nil)
                    Button("Allow Access") { Task { await model.askAll() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.asking != nil)
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .focusEffectDisabled()
        .task { await model.load() }
    }

    @ViewBuilder
    private func statusLabel(_ row: WelcomeModel.Row) -> some View {
        if model.asking == row.app.name {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Asking…").foregroundStyle(.secondary)
            }
        } else {
            switch row.status {
            case .allowed:
                Label { Text("Allowed") } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            case .denied:
                Label { Text("Not allowed") } icon: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                }
            case .notAsked:
                Text("Not asked yet").foregroundStyle(.secondary)
            case .notInstalled:
                Text("Not installed").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Model

/// What the Welcome window shows: each document app and whether macOS lets M363-Defer ask it.
@MainActor
final class WelcomeModel: ObservableObject {
    struct Row: Identifiable {
        let app: OfficeApp
        var status: AutomationStatus
        var id: String { app.bundleID }
    }

    @Published var rows: [Row]
    /// The app macOS is being asked about now.
    @Published var asking: String?
    @Published var hasAsked = false

    init() {
        rows = Automation.documentApps.map { app in
            Row(app: app, status: app.url == nil ? .notInstalled : Automation.remembered(app) ?? .notAsked)
        }
    }

    /// Nothing left to ask: every app is allowed, refused, or not installed.
    var nothingToAsk: Bool { rows.allSatisfy { $0.status != .notAsked } }
    var anyDenied: Bool { rows.contains { $0.status == .denied } }

    /// Fills in what macOS says now for the apps that are running, without prompting. For the others,
    /// the last answer stands.
    func load() async {
        for index in rows.indices
        where rows[index].status != .notInstalled && rows[index].app.runningApplication != nil {
            guard let status = await Automation.status(of: rows[index].app, ask: false) else { continue }
            rows[index].status = status
            Automation.remember(status, for: rows[index].app)
        }
    }

    func askAll() async {
        for index in rows.indices where rows[index].status == .notAsked {
            asking = rows[index].app.name
            rows[index].status = await Automation.request(rows[index].app)
        }
        asking = nil
        hasAsked = true
    }
}
