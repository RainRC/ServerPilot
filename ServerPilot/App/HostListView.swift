import SwiftUI
import Foundation
import UniformTypeIdentifiers

struct HostListView: View {
    @Environment(HostStore.self) private var store
    @Environment(ConnectionPool.self) private var pool

    @State private var showingAdd = false
    @State private var editingHost: Host?
    @State private var showingSettings = false
    @State private var showingImportFile = false
    @State private var showingImportURL = false
    @State private var importMessage: String?
    @State private var showingImportMessage = false

    var body: some View {
        NavigationStack {
            List {
                if let error = store.lastError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }

                if store.hosts.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("还没有服务器", systemImage: "server.rack")
                        } description: {
                            Text("添加一台服务器，或导入预设。预设不包含密码。")
                        } actions: {
                            Button("添加服务器") {
                                showingAdd = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(store.hosts) { host in
                            HostRow(host: host)
                                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                    Button {
                                        editingHost = host
                                    } label: {
                                        Label("编辑", systemImage: "pencil")
                                    }
                                    .tint(.blue)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pool.remove(hostID: host.id)
                                        WebViewStore.shared.removeAll(forHost: host.id)
                                        store.delete(host)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
            .navigationTitle("服务器")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingImportFile = true
                        } label: {
                            Label("从文件导入预设", systemImage: "doc")
                        }
                        Button {
                            showingImportURL = true
                        } label: {
                            Label("从 URL 导入预设", systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }

                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                HostHomeView(hostID: id)
            }
            .sheet(isPresented: $showingAdd) {
                HostFormView()
            }
            .sheet(item: $editingHost) { host in
                HostFormView(host: host)
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showingImportURL) {
                PresetURLImportView()
            }
            .fileImporter(
                isPresented: $showingImportFile,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
            .alert("导入预设", isPresented: $showingImportMessage) {
                Button("好") {}
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer {
                if access {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                let hosts = try PresetImporter.decode(data)
                let count = store.mergePresetHosts(hosts)
                if let error = store.lastError {
                    importMessage = error
                } else {
                    importMessage = "已导入 \(count) 台服务器。请在编辑中填写密码。"
                }
            } catch {
                importMessage = error.localizedDescription
            }
            showingImportMessage = true

        case .failure(let error):
            importMessage = error.localizedDescription
            showingImportMessage = true
        }
    }
}

struct HostRow: View {
    let host: Host

    @State private var revealed = false

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: host.id) {
                HStack(spacing: 12) {
                    Image(systemName: "server.rack")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 11))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(host.name.isEmpty ? "未命名服务器" : host.name)
                            .font(.headline)
                            .lineLimit(1)
                        PrivacyText(
                            text: "\(host.username)@\(host.hostname):\(host.port)",
                            revealed: revealed,
                            mask: "\(host.username)@\(MaskedHost.mask(host.hostname)):\(host.port)",
                            font: .caption.monospaced(),
                            lineLimit: 1
                        )
                    }

                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Button {
                revealed.toggle()
            } label: {
                Image(systemName: revealed ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(revealed ? "隐藏完整地址" : "显示完整地址")
        }
        .onAppear {
            revealed = false
        }
    }
}
