import SwiftUI

/// Shown instead of the M when the M is behind or left of the notch: the same choices as its menu.
struct NoticeView: View {
    @ObservedObject var state: AppState
    let onShow: () -> Void
    let onUpdateNow: () -> Void
    let onDefer: () -> Void
    let onDetails: () -> Void
    let onAbout: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                AppIcon(size: 48)
                Text("Microsoft AutoUpdate has updates waiting.").font(.headline)
            }
            HStack(spacing: 10) {
                Button("Details", action: onDetails)
                Spacer()
                Button("Defer…", action: onDefer)
                Button("Update now", action: onUpdateNow)
                Button("About", action: onAbout)
                Button("Show", action: onShow).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .focusEffectDisabled()
    }
}
