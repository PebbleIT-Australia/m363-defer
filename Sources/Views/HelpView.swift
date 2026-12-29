import SwiftUI

/// Help: what M363-Defer does and what each choice does.
struct HelpView: View {
    let onClose: () -> Void

    /// With Auto-hide on, how many minutes the M stays before it hides.
    private var hideMinutes: Int { Int(AppState.autoHideDelay / 60) }

    /// The countdown's range as Help states it, such as "1 to 60".
    private var minutes: String {
        "\(AppState.countdownRange.lowerBound) to \(AppState.countdownRange.upperBound)"
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        AppIcon(size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("M363-Defer Help").font(.windowTitle)
                            Text("M365 updates when you choose.").foregroundStyle(.secondary)
                        }
                    }

                    topic("What it does", SharedText.whatItDoes)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("The M in the menu bar").font(.headline)
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                menuBarStateRow(symbol: "M", detail: "Gold M: updates are waiting.")
                                Divider()
                                menuBarStateRow(symbol: "Mᶻᶻ", detail: """
                                    Sleeping M: updates are deferred. Hold the pointer over it to see until when.
                                    """, alert: false)
                                Divider()
                                menuBarStateRow(symbol: "–", detail: """
                                    No M (with Auto-hide on): nothing is waiting. The M stays for \
                                    \(hideMinutes) minutes after it's last needed, and for \(hideMinutes) minutes when \
                                    you start or open M363-Defer again.
                                    """, alert: false)
                            }
                            .padding(6)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Choices in its menu").font(.headline)
                        GroupBox {
                            VStack(alignment: .leading, spacing: 10) {
                                choice("Show", """
                                    Brings Microsoft AutoUpdate forward so you can update in its own window. It \
                                    stays until you close it or choose Defer…. The next time it opens on its own, \
                                    it's kept out of your way again.
                                    """)
                                Divider()
                                choice("Update now", """
                                    Checks Word, Excel and PowerPoint for unsaved documents, then when its countdown \
                                    ends closes the M365 apps, installs the updates and, once they're all installed, \
                                    reopens the apps it closed, \(Int(UpdateRunner.reopenInterval)) seconds apart. \
                                    The countdown of \(AppState.defaultCountdownMinutes) minutes is the initial value \
                                    upon install, which you can change to a range of \(minutes) minutes. \
                                    Apps with unsaved documents, apps that can't be checked, and Teams while it's \
                                    using the microphone, are left open. Once it's safe, M363-Defer closes them, \
                                    installs their updates and reopens them. If you close one yourself, its update \
                                    installs and it stays closed. Choose Cancel to defer instead.
                                    """)
                                Divider()
                                choice("Defer…", """
                                    Puts the updates off for a number of hours or days, or until a date and time. \
                                    When the time comes, Update now starts, unless the updates have already been \
                                    installed.
                                    """)
                                Divider()
                                choice("Details", """
                                    Microsoft's latest M365 for Mac release, what is waiting on this Mac, and the 3 \
                                    updates before.
                                    """)
                                Divider()
                                choice("About", "The version of M363-Defer and other Pebble IT apps for Mac.")
                                Divider()
                                choice("Hide now", """
                                    While nothing is waiting or deferred, hides the M at once, with Auto-hide on or \
                                    off. It comes back when updates are waiting, or when you start or open M363-Defer \
                                    again. With Auto-hide off, it then stays until you choose Hide now again or turn \
                                    Auto-hide on.
                                    """)
                            }
                            .padding(6)
                        }
                    }

                    topic("When the M is behind the notch", """
                        On a Mac with a notch, the M can end up hidden behind it. The same choices then \
                        appear in a small window at the top of the screen.
                        """)

                    topic("Settings", """
                        Choose Settings… in the M's menu, or open M363-Defer again from Applications or \
                        Spotlight (which also brings the M back for \(hideMinutes) minutes), to turn Auto-hide \
                        on or off, keep AutoUpdate out of the app switcher (on by default: \
                        AutoUpdate is closed whenever it opens on its own, and the M shows when updates are waiting), \
                        set the Countdown timer (a range of \(minutes) minutes is permitted), \
                        or choose the alert colour (gold, teal or red). \
                        Quit M363-Defer is also in the menu.

                        Check for M363-Defer updates automatically: once a day, M363-Defer checks for a new \
                        version of itself. When there is one, Install M363-Defer appears in the menu. Nothing \
                        opens on its own.
                        """)
                }
                .padding(20)
            }
            Divider()
            DialogButtons {
                Button("Close", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 520, height: 640)
        .focusEffectDisabled()
    }

    private func topic(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(body).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func menuBarStateRow(symbol: String, detail: String, alert: Bool = true) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(symbol).font(.menuBarM)
                .foregroundStyle(alert ? Color(nsColor: AlertColor.gold.color) : Color.primary)
                .frame(width: 36, alignment: .leading)
            Text(detail).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func choice(_ name: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).fontWeight(.semibold)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
