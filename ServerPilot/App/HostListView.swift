import SwiftUI

struct HostListView: View {
    @Environment(HostStore.self) private var store
    @Environment(ConnectionPool.self) private var pool

    @State private var showingAdd = false
    @State private var editingHost: Host?
    @State private var showingSettings = false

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
                            Text("添加一台服务器，查看状态、打开面板和建立 SSH 连接。")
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
                            NavigationLink(value: host.id) {
                                HostRow(host: host)
                            }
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAdd = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let host = store.host(id: id) {
                    HostHomeView(host: host)
                } else {
                    ContentUnavailableView("服务器不存在", systemImage: "questionmark.circle")
                }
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
        }
    }
}

struct HostRow: View {
    let host: Host

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "server.rack")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 11))

            VStack(alignment: .leading, spacing: 3) {
                Text(host.name)
                    .font(.headline)
                Text("\(host.username)@\(host.hostname):\(host.port)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if host.profile == .mutsumi {
                    Text("睦头 · AstrBot 服务器")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }
}
