import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ConnectionPool.self) private var pool

    @State private var appKeyPublic = ""
    @AppStorage("statusPollingInterval") private var pollingInterval: Double = 5
    @Bindable private var languageStore = LanguageStore.shared

    var body: some View {
        NavigationStack {
            List {
                Section(L("App 密钥")) {
                    Text(appKeyPublic.isEmpty ? L("正在生成…") : appKeyPublic)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button(L("复制公钥")) {
                        UIPasteboard.general.string = appKeyPublic
                    }
                    .disabled(appKeyPublic.isEmpty)
                    Text(L("密钥只保存在本机钥匙串。把公钥加入服务器的 ~/.ssh/authorized_keys 后，可在编辑服务器时选择「App 密钥」。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L("语言")) {
                    Picker(L("语言"), selection: $languageStore.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Picker(L("轮询周期"), selection: $pollingInterval) {
                        Text(L("关闭轮询")).tag(0.0)
                        Text(L("2 秒")).tag(2.0)
                        Text(L("5 秒")).tag(5.0)
                        Text(L("10 秒")).tag(10.0)
                        Text(L("15 秒")).tag(15.0)
                        Text(L("30 秒")).tag(30.0)
                        Text(L("60 秒")).tag(60.0)
                        Text(L("120 秒")).tag(120.0)
                    }
                } header: {
                    Text(L("状态轮询"))
                } footer: {
                    Text(L("仅在首页或状态页可见时轮询；切换到其他页面或进入后台会停止。"))
                }

                Section(L("连接管理")) {
                    Button(L("断开所有 SSH 连接"), role: .destructive) {
                        pool.disconnectAll()
                    }
                }

                Section(L("关于")) {
                    LabeledContent(L("版本")) {
                        Text(version)
                    }
                    LabeledContent(L("构建")) {
                        Text(build)
                    }
                    Text(L("ServerPilot 通过 SSH 连接服务器，密码和私钥只保存在本机钥匙串。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L("设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                appKeyPublic = (try? AppKey.publicKeyString()) ?? ""
            }
            .onChange(of: languageStore.language) { _, newValue in
                UserDefaults.standard.set(newValue.rawValue, forKey: "appLanguage")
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
