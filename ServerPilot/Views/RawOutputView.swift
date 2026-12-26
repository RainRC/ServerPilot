import SwiftUI

struct RawOutputView: View {
    let title: String
    let output: String
    let stderr: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !stderr.isEmpty {
                        Text("stderr")
                            .font(.headline)
                        PrivacyRevealText(
                            text: stderr,
                            font: .caption.monospaced()
                        )
                            .textSelection(.enabled)
                    }
                    Text("stdout")
                        .font(.headline)
                    if output.isEmpty {
                        Text("（无输出）")
                            .font(.caption.monospaced())
                    } else {
                        PrivacyRevealText(
                            text: output,
                            font: .caption.monospaced()
                        )
                        .textSelection(.enabled)
                    }
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}
