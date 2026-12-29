import SwiftUI

/// Update now: checks for unsaved documents, then counts down to Proceed.
struct UpdateNowView: View {
    @ObservedObject var model: UpdateNowModel
    let onCancel: () -> Void
    let onProceed: () -> Void

    private var countdownText: String {
        String(format: "%d:%02d", model.secondsLeft / 60, model.secondsLeft % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                AppIcon(size: 64)
                VStack(alignment: .leading, spacing: 8) {
                    if !model.hasScanned {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Checking for unsaved documents…").font(.headline)
                        }
                    } else if model.keptOpen.isEmpty {
                        Text("No unsaved documents found.").font(.headline)
                    } else {
                        Text("""
                            These apps will be left open for now, and updated once they can be closed safely:
                            """)
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(model.keptOpen) { kept in
                                Text("• \(kept.app.name): \(kept.reason.label)")
                            }
                        }
                    }
                    Text(model.keptOpen.isEmpty
                         ? "M365 apps will close for the update and reopen afterwards."
                         : "The other M365 apps will close for the update and reopen afterwards.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Proceeding in \(countdownText)")
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                        .padding(.top, 4)
                }
            }
            DialogButtons {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                // The default (Enter) once the dialog has the keyboard: at once when the user chose
                // Update now, after a click on it when a deferral ended.
                Button("Proceed", action: onProceed)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        .focusEffectDisabled()
    }
}

// MARK: - Model

/// Why an app stays open during Update now.
enum KeptReason {
    case unsaved, uncheckable, microphone

    var label: String {
        switch self {
        case .unsaved: "unsaved documents"
        case .uncheckable: "could not be checked"
        case .microphone: "using the microphone"
        }
    }
}

/// An app Update now leaves open, and why.
struct KeptApp: Identifiable {
    let app: OfficeApp
    let reason: KeptReason
    var id: String { app.bundleID }
}

/// What the Update now dialog shows, filled in while its countdown runs.
@MainActor
final class UpdateNowModel: ObservableObject {
    @Published var hasScanned = false
    @Published var keptOpen: [KeptApp] = []
    @Published var secondsLeft: Int
    /// When the countdown ends and Update now proceeds.
    let deadline: Date
    /// msupdate's list of waiting updates; nil until it answers or if it couldn't be asked.
    var pending: [PendingUpdate]?
    var hasCheckedPending = false

    init(deadline: Date) {
        self.deadline = deadline
        secondsLeft = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
    }

    func scan() async {
        async let list = MSUpdate.list()
        var kept: [KeptApp] = []
        for app in OfficeApp.all where app.runningApplication != nil {
            if let reason = await OfficeChecks.reasonToKeepOpen(app) { kept.append(KeptApp(app: app, reason: reason)) }
        }
        keptOpen = kept
        hasScanned = true
        let summary = kept.map { "\($0.app.name) (\($0.reason))" }.joined(separator: ", ")
        logger.info("Update now scan: left open \(summary, privacy: .public)")
        pending = await list
        hasCheckedPending = true
    }
}
