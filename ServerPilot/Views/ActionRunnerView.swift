import SwiftUI
import UIKit

struct ActionRunnerView: View {
    let action: ServerAction
    let controller: ConnectionController

    @Environment(\.dismiss) private var dismiss
    @State private var result: CommandResult?
    @State private var errorMessage: String?
    @State private var isRunning = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Image(systemName: action.symbol)
                            .foregroundStyle(action.kind.color)
                        Text(action.title)
                            .font(.headline)
                    }

                    Text(sanitize(action.command))
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12)
                        )

                    if isRunning {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(L("正在执行…"))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                    }

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "xmark.octagon")
                            Text(sanitize(errorMessage))
                                .font(.footnote)
                        }
                        .foregroundStyle(.red)
                    }

                    if let result {
                        CommandResultSummary(result: result)
                        Group {
                            if result.combinedOutput.isEmpty {
                                Text(L("（无输出）"))
                                    .font(.caption.monospaced())
                            } else {
                                Text(sanitize(result.combinedOutput))
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                Color(uiColor: .secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                    }
                }
                .padding()
            }
            .navigationTitle(L("执行结果"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let result {
                        Button {
                            UIPasteboard.general.string = result.combinedOutput
                        } label: {
                            Label(L("复制"), systemImage: "doc.on.doc")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) {
                        dismiss()
                    }
                }
            }
            .interactiveDismissDisabled(isRunning)
        }
        .task {
            await run()
        }
    }

    private func run() async {
        isRunning = true
        errorMessage = nil
        result = nil
        do {
            result = try await controller.run(action.command, timeout: action.timeout)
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

struct CommandResultSummary: View {
    let result: CommandResult

    var body: some View {
        HStack(spacing: 8) {
            if result.timedOut {
                Label(L("超时"), systemImage: "clock")
                    .foregroundStyle(.orange)
            } else if let code = result.exitCode, code != 0 {
                Label(L("退出码 %d", code), systemImage: "xmark.circle")
                    .foregroundStyle(.red)
            } else if let code = result.exitCode {
                Label(L("退出码 %d", code), systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            } else {
                Label(L("未返回退出码"), systemImage: "questionmark.circle")
                    .foregroundStyle(.orange)
            }

            Spacer()

            Text(String(format: "%.2f s", result.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            if result.truncated {
                Text(L("已截断"))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}
