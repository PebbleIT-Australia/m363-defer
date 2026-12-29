import SwiftUI

struct DeferView: View {
    enum Mode: CaseIterable, Identifiable {
        case hours, days, date

        var id: Self { self }

        var label: String {
            switch self {
            case .hours: "Hours"
            case .days: "Days"
            case .date: "Date and time"
            }
        }
    }

    /// The most hours that can be chosen: a week.
    private static let maxHours = 168
    /// The most days that can be chosen.
    private static let maxDays = 120

    @State var mode: Mode = .hours
    @State private var amount = 1
    /// The day chosen on the calendar and the time chosen on the clock, kept apart so picking one never
    /// changes the other. Both default to an hour from now, which late in the
    /// evening is tomorrow.
    @State private var day = Date().addingTimeInterval(3600)
    @State private var time = Date().addingTimeInterval(3600)
    let onDefer: (Date) -> Void
    let onCancel: () -> Void

    /// The most hours or days that can be chosen.
    private var limit: Int { mode == .hours ? Self.maxHours : Self.maxDays }
    private var count: Int { min(max(1, amount), limit) }

    private var chosenDateTime: Date {
        let calendar = Calendar.current
        let d = calendar.dateComponents([.year, .month, .day], from: day)
        let t = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(from: DateComponents(year: d.year, month: d.month, day: d.day,
                                                  hour: t.hour, minute: t.minute)) ?? day
    }

    private var until: Date {
        switch mode {
        case .hours: Date().addingTimeInterval(Double(count) * 3600)
        case .days: Calendar.current.date(byAdding: .day, value: count, to: Date()) ?? Date()
        case .date: chosenDateTime
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Defer", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            GroupBox {
                Group {
                    switch mode {
                    case .hours, .days:
                        HStack(spacing: 8) {
                            TextField("", value: $amount, format: .number)
                                .frame(width: 56)
                                .multilineTextAlignment(.trailing)
                            Stepper("", value: $amount, in: 1...limit)
                                .labelsHidden()
                            Text(mode == .hours ? (count == 1 ? "hour" : "hours") : (count == 1 ? "day" : "days"))
                            Spacer()
                        }
                        // A typed amount, or one carried over from the other unit, is kept in range.
                        .onChange(of: amount) { if amount != count { amount = count } }
                        .onChange(of: mode) { if amount != count { amount = count } }
                    case .date:
                        HStack(alignment: .center, spacing: 24) {
                            DatePicker("", selection: $day, in: Calendar.current.startOfDay(for: Date())...,
                                       displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .labelsHidden()
                            VStack(spacing: 10) {
                                Text(time.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 32, weight: .medium, design: .rounded).monospacedDigit())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                                DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                                    .datePickerStyle(.stepperField)
                                    .labelsHidden()
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(8)
            }

            Text("Until \(until.formatted(date: .complete, time: .shortened))")
                .foregroundStyle(.secondary)

            Label {
                Text("""
                    M365 updates can include important security fixes. Deferring them leaves those fixes \
                    waiting until you update.
                    """)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            }
            .font(.callout)

            DialogButtons {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Defer") { onDefer(until) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(until <= Date())
            }
        }
        .padding(20)
        .frame(width: 440)
        .focusEffectDisabled()
    }
}
