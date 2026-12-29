import SwiftUI

/// The MIT License, as shipped in the app.
struct LicenseView: View {
    let onClose: () -> Void

    /// The licence's paragraphs, with the file's fixed line breaks joined so the window wraps them.
    private static let paragraphs: [String] = {
        let text = Bundle.main.url(forResource: "LICENSE", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        return text.components(separatedBy: "\n\n")
            .map { $0.split(separator: "\n").joined(separator: " ") }
            .filter { !$0.isEmpty }
    }()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(Self.paragraphs.enumerated()), id: \.offset) { index, paragraph in
                        Text(paragraph)
                            .font(index == 0 ? .headline : .callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .frame(height: 400)
            Divider()
            DialogButtons {
                Button("Close", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 520)
        .focusEffectDisabled()
    }
}
