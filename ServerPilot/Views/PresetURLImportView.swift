import SwiftUI
import Foundation

struct PresetURLImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HostStore.self) private var store

    @State private var urlString = ""
    @State private var isLoading = false
    @State private var message: String?
    @State private var isError = false
    @State private var showingMessage = false

    var body: some View {
        NavigationStack {
            Form {
                Section("预设 URL") {
                    TextField("https://example.com/preset.json", text: $urlString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await load() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading {
                                ProgressView()
                            }
                            Text(isLoading ? "正在导入…" : "导入")
                        }
                    }
                    .disabled(isLoading || urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section {
                    Text("仅支持 HTTPS。预设文件不包含密码；导入后请在服务器编辑页填写密码。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("从 URL 导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
            }
            .alert(isError ? "导入失败" : "导入完成", isPresented: $showingMessage) {
                Button("好") {
                    if !isError {
                        dismiss()
                    }
                }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func load() async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https" else {
            message = PresetError.notHTTPS.errorDescription
            isError = true
            showingMessage = true
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse,
               !(200...299).contains(http.statusCode) {
                throw PresetError.httpStatus(http.statusCode)
            }
            let hosts = try PresetImporter.decode(data)
            let count = store.mergePresetHosts(hosts)
            if let error = store.lastError {
                message = error
                isError = true
            } else {
                message = "已导入 \(count) 台服务器。请在编辑中填写密码。"
                isError = false
            }
            showingMessage = true
        } catch {
            message = error.localizedDescription
            isError = true
            showingMessage = true
        }
    }
}
