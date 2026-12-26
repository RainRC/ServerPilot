import SwiftUI
import UIKit

struct HostFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HostStore.self) private var store
    @Environment(ConnectionPool.self) private var pool

    private let original: Host?

    @State private var draft: Host
    @State private var password = ""
    @State private var hasStoredPassword = false
    @State private var appKeyPublic = ""
    @State private var errorMessage: String?
    @State private var showingError = false
    @State private var showingClearPassword = false

    init(host: Host? = nil) {
        self.original = host
        if let host {
            _draft = State(initialValue: host)
        } else {
            _draft = State(initialValue: Host.makeEmpty())
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务器") {
                    TextField("名称", text: $draft.name)
                    TextField("地址", text: $draft.hostname)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("端口", value: $draft.port, format: .number)
                        .keyboardType(.numberPad)
                    TextField("用户名", text: $draft.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("认证") {
                    Picker("认证方式", selection: $draft.auth) {
                        ForEach(AuthMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)

                    if draft.auth == .password {
                        SecureField("密码", text: $password)
                            .textContentType(.password)

                        if hasStoredPassword {
                            Text("已保存密码；留空表示保持不变。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("清除已保存密码", role: .destructive) {
                                showingClearPassword = true
                            }
                        }
                    } else {
                        Text(appKeyPublic.isEmpty ? "正在生成 App 密钥…" : appKeyPublic)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Button("复制公钥") {
                            UIPasteboard.general.string = appKeyPublic
                        }
                        .disabled(appKeyPublic.isEmpty)
                        Text("把公钥加入服务器的 ~/.ssh/authorized_keys 后即可使用密钥登录。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("模板") {
                    Picker("服务器模板", selection: $draft.profile) {
                        ForEach(HostProfile.allCases) { profile in
                            Text(profile.title).tag(profile)
                        }
                    }
                    .onChange(of: draft.profile) { _, _ in
                        draft.applyProfileTemplate()
                    }

                    Text(draft.profile.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("切换模板会重置面板、操作、服务和健康检查。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(original == nil ? "添加服务器" : "编辑服务器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("无法保存", isPresented: $showingError) {
                Button("好") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .confirmationDialog(
                "清除已保存的密码？",
                isPresented: $showingClearPassword,
                titleVisibility: .visible
            ) {
                Button("清除", role: .destructive) {
                    KeychainStore.delete(account: KeychainStore.passwordAccount(for: draft.id))
                    hasStoredPassword = false
                    password = ""
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                if let original, original.auth == .password {
                    hasStoredPassword = KeychainStore.getString(
                        account: KeychainStore.passwordAccount(for: original.id)
                    ) != nil
                }
                appKeyPublic = (try? AppKey.publicKeyString()) ?? ""
            }
        }
    }

    private func save() {
        var host = draft
        host.name = host.name.trimmingCharacters(in: .whitespacesAndNewlines)
        host.hostname = host.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        host.username = host.username.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !host.name.isEmpty else {
            showError("请输入名称。")
            return
        }
        guard !host.hostname.isEmpty, !host.hostname.contains(" ") else {
            showError("请输入有效的服务器地址。")
            return
        }
        guard !host.username.isEmpty else {
            showError("请输入用户名。")
            return
        }
        guard (1...65535).contains(host.port) else {
            showError("端口必须在 1–65535 之间。")
            return
        }

        if host.auth == .password {
            if !password.isEmpty {
                do {
                    try KeychainStore.setString(
                        password,
                        account: KeychainStore.passwordAccount(for: host.id)
                    )
                    hasStoredPassword = true
                } catch {
                    showError(error.localizedDescription)
                    return
                }
            } else if !hasStoredPassword {
                showError("请输入密码，或改用 App 密钥。")
                return
            }
        }

        if original == nil {
            store.add(host)
        } else {
            store.update(host)
        }

        if let error = store.lastError {
            showError(error)
            return
        }

        pool.invalidate(hostID: host.id)
        dismiss()
    }

    private func showError(_ message: String) {
        errorMessage = message
        showingError = true
    }
}
