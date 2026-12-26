import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ConnectionPool.self) private var pool

    @State private var appKeyPublic = ""
    @AppStorage("statusPollingInterval") private var pollingInterval: Double = 30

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

                Section {
                    Picker("轮询周期", selection: $pollingInterval) {
                        Text("关闭").tag(0.0)
                        Text("15 秒").tag(15.0)
                        Text("30 秒").tag(30.0)
                        Text("60 秒").tag(60.0)
                        Text("120 秒").tag(120.0)
                    }
                } header: {
                    Text("状态轮询")
                } footer: {
                    Text("仅在状态页可见时轮询；切换到其他标签或进入后台会停止。")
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
