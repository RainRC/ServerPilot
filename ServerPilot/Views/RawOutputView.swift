import SwiftUI

struct RawOutputView: View {
    let title: String
    let output: String
    let stderr: String
    let hostname: String
    let serverHostname: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !stderr.isEmpty {
                        Text("stderr")
                            .font(.headline)
                        Text(sanitize(stderr))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    Text("stdout")
                        .font(.headline)
                    if output.isEmpty {
                        Text(L("（无输出）"))
                            .font(.caption.monospaced())
                    } else {
                        Text(sanitize(output))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func sanitize(_ text: String) -> String {
        PrivacySanitizer.sanitize(
            text,
            hostname: hostname,
            serverHostname: serverHostname
        )
    }
}
