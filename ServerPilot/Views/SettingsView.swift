import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ConnectionPool.self) private var pool

    @State private var appKeyPublic = ""

    var body: some View {
        NavigationStack {
            List {
                Section("App 密钥") {
                    Text(appKeyPublic.isEmpty ? "正在生成…" : appKeyPublic)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button("复制公钥") {
                        UIPasteboard.general.string = appKeyPublic
                    }
                    .disabled(appKeyPublic.isEmpty)
                    Text("密钥只保存在本机钥匙串。把公钥加入服务器的 ~/.ssh/authorized_keys 后，可在编辑服务器时选择「App 密钥」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("连接") {
                    Button("断开所有 SSH 连接", role: .destructive) {
                        pool.disconnectAll()
                    }
                }

                Section("关于") {
                    LabeledContent("版本") {
                        Text(version)
                    }
                    LabeledContent("构建") {
                        Text(build)
                    }
                    Text("ServerPilot 通过 SSH 连接服务器，密码和私钥只保存在本机钥匙串。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                appKeyPublic = (try? AppKey.publicKeyString()) ?? ""
            }
        }
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }
}
