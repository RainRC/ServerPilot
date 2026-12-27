import SwiftUI

struct CustomCommandView: View {
    let controller: ConnectionController

    @Environment(\.dismiss) private var dismiss
    @State private var command = ""
    @State private var result: CommandResult?
    @State private var errorMessage: String?
    @State private var isRunning = false

    var body: some View {
        NavigationStack {
            Form {
                Section(L("命令")) {
                    TextField(L("例如：docker ps"), text: $command, axis: .vertical)
                        .lineLimit(3...10)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Button {
                        Task { await run() }
                    } label: {
                        HStack(spacing: 8) {
                            if isRunning {
                                ProgressView()
                            }
                            Text(isRunning ? L("正在执行…") : L("运行"))
                        }
                    }
                    .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isRunning)
                }

                if let errorMessage {
                    Section {
                        Text(sanitize(errorMessage))
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if let result {
                    Section(L("结果")) {
                        CommandResultSummary(result: result)
                        if result.combinedOutput.isEmpty {
                            Text(L("（无输出）"))
                                .font(.caption.monospaced())
                        } else {
                            Text(sanitize(result.combinedOutput))
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle(L("自定义命令"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("关闭")) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func run() async {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isRunning = true
        errorMessage = nil
        result = nil
        do {
            result = try await controller.run(trimmed, timeout: 120)
        } catch {
            errorMessage = error.localizedDescription
        }
        isRunning = false
    }

    private func sanitize(_ text: String) -> String {
        PrivacySanitizer.sanitize(
            text,
            hostname: controller.host.hostname,
            serverHostname: controller.status?.hostname ?? ""
        )
    }
}
