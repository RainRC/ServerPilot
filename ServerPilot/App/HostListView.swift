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
    @State private var isVisible = false
    @AppStorage("statusPollingInterval") private var pollingInterval: Double = 5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if let error = store.lastError {
                        Label(L(error), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if store.hosts.isEmpty {
                        ContentUnavailableView {
                            Label(L("还没有服务器"), systemImage: "server.rack")
                        } description: {
                            Text(L("添加一台服务器，或导入预设。预设不包含密码。"))
                        } actions: {
                            Button(L("添加服务器")) {
                                showingAdd = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 16) {
                            ForEach(store.hosts) { host in
                                NavigationLink(value: host.id) {
                                    HostCard(host: host, controller: pool.controller(for: host))
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button {
                                        editingHost = host
                                    } label: {
                                        Label(L("编辑"), systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        delete(host)
                                    } label: {
                                        Label(L("删除"), systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(L("设置"))
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showingImportFile = true
                        } label: {
                            Label(L("从文件导入预设"), systemImage: "doc")
                        }
                        Button {
                            showingImportURL = true
                        } label: {
                            Label(L("从 URL 导入预设"), systemImage: "link")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel(L("导入预设"))

                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(L("添加服务器"))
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
            .alert(L("导入预设"), isPresented: $showingImportMessage) {
                Button(L("好")) {}
            } message: {
                Text(importMessage ?? "")
            }
            .onAppear {
                isVisible = true
            }
            .onDisappear {
                isVisible = false
            }
            .task(id: "\(pollingInterval)-\(isVisible)") {
                await pollHosts()
            }
        }
    }

    @MainActor
    private func pollHosts() async {
        guard isVisible, pollingInterval > 0 else { return }
        let interval = Int(pollingInterval)
        while !Task.isCancelled {
            if !isVisible { return }
            await refreshAllHosts()
            try? await Task.sleep(for: .seconds(Double(interval)))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("概览"))
                .font(.largeTitle.bold())
            Text(
                Date.now.formatted(
                    .dateTime
                        .weekday(.wide)
                        .month(.abbreviated)
                        .day()
                        .locale(LanguageStore.shared.language.locale)
                )
            )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @MainActor
    private func refreshAllHosts() async {
        for host in store.hosts {
            let controller = pool.controller(for: host)
            if case .connected = controller.state {
                await controller.refresh()
            } else {
                await controller.connectIfNeeded()
            }
        }
    }

    private func delete(_ host: Host) {
        pool.remove(hostID: host.id)
        WebViewStore.shared.removeAll(forHost: host.id)
        store.delete(host)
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
                    importMessage = L(error)
                } else {
                    importMessage = L("已导入 %d 台服务器。请在编辑中填写密码。", count)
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
