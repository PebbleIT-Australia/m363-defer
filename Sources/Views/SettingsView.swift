import SwiftUI

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var selfUpdater: SelfUpdater
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    SettingSwitch("Auto-hide", isOn: $state.autoHide)
                    Divider()
                    SettingSwitch("Keep AutoUpdate out of the app switcher", isOn: $state.quitsAutoUpdateOnLaunch)
                    Divider()
                    LabeledContent("Countdown timer") {
                        HStack(spacing: 8) {
                            CountdownMinutesField(value: $state.countdownMinutes)
                            Stepper("Countdown timer", value: $state.countdownMinutes, in: AppState.countdownRange)
                                .labelsHidden()
                            Text(state.countdownMinutes == 1 ? "minute" : "minutes")
                        }
                    }
                    Divider()
                    LabeledContent("Alert colour") {
                        HStack(spacing: 10) {
                            Text("M").font(.menuBarM)
                                .foregroundStyle(Color(nsColor: state.alertColor.color))
                            Picker("Alert colour", selection: $state.alertColor) {
                                ForEach(AlertColor.allCases) { color in
                                    Text(color.label).tag(color)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    Divider()
                    SettingSwitch("Check for M363-Defer updates automatically", isOn: $selfUpdater.automaticChecks)
                }
                .padding(8)
            }
            DialogButtons {
                Button("Close", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .focusEffectDisabled()
    }
}

/// A field for a whole number of minutes, 1 to 60: only digits can be typed, 2 at most, and a number
/// outside the range becomes the nearest end of it. Left empty, it goes back to the value it had.
private struct CountdownMinutesField: View {
    @Binding var value: Int
    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        TextField("Countdown timer", text: $text)
            .labelsHidden()
            .frame(width: 44)
            .multilineTextAlignment(.trailing)
            .focused($isEditing)
            .onAppear { text = String(value) }
            .onChange(of: text) { _, typed in
                let digits = String(typed.filter(\.isASCIIDigit).prefix(2))
                if digits != typed { text = digits; return }
                guard let number = Int(digits) else { return }
                let clamped = AppState.clampCountdown(number)
                if clamped != value { value = clamped }
                if clamped != number { text = String(clamped) }
            }
            .onChange(of: value) { _, new in
                if Int(text) != new { text = String(new) }
            }
            .onChange(of: isEditing) { _, now in
                if !now, Int(text) == nil { text = String(value) }
            }
            .onSubmit { if Int(text) == nil { text = String(value) } }
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
