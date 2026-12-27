import SwiftUI

struct HostHomeView: View {
    let hostID: UUID

    @Environment(HostStore.self) private var store
    @Environment(ConnectionPool.self) private var pool

    @State private var controller: ConnectionController?
    @State private var selectedTab = 0
    @State private var showingDisconnect = false

    var body: some View {
        Group {
            if let host = store.host(id: hostID) {
                if let controller {
                    TabView(selection: $selectedTab) {
                        DashboardView(controller: controller)
                            .tabItem {
                                Label(L("状态"), systemImage: "gauge")
                            }
                            .tag(0)

                        PanelsView(host: host, controller: controller)
                            .tabItem {
                                Label(L("面板"), systemImage: "rectangle.on.rectangle")
                            }
                            .tag(1)

                        ActionsView(host: host, controller: controller)
                            .tabItem {
                                Label(L("操作"), systemImage: "bolt")
                            }
                            .tag(2)

                        TerminalTabView(host: host, controller: controller)
                            .tabItem {
                                Label(L("终端"), systemImage: "terminal")
                            }
                            .tag(3)

                        FileBrowserView(host: host, controller: controller)
                            .tabItem {
                                Label(L("文件"), systemImage: "folder")
                            }
                            .tag(4)
                    }
                } else {
                    ProgressView(L("准备连接…"))
                }
            } else {
                ContentUnavailableView(L("服务器不存在"), systemImage: "questionmark.circle")
            }
        }
        .navigationTitle(hostName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        Task {
                            await controller?.disconnect()
                            await controller?.connect()
                        }
                    } label: {
                        Label(L("重新连接"), systemImage: "arrow.clockwise")
                    }

                    Button(role: .destructive) {
                        showingDisconnect = true
                    } label: {
                        Label(L("断开连接"), systemImage: "xmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            L("断开 SSH 连接？"),
            isPresented: $showingDisconnect,
            titleVisibility: .visible
        ) {
            Button(L("断开"), role: .destructive) {
                Task { await controller?.disconnect() }
            }
            Button(L("取消"), role: .cancel) {}
        }
        .onAppear {
            guard let host = store.host(id: hostID) else { return }
            if controller == nil {
                controller = pool.controller(for: host)
            } else {
                controller?.updateHost(host)
            }
            if let controller {
                Task { await controller.connectIfNeeded() }
            }
        }
        .onChange(of: store.host(id: hostID)) { _, newHost in
            guard let newHost else { return }
            if controller == nil {
                controller = pool.controller(for: newHost)
            } else {
                controller?.updateHost(newHost)
            }
        }
    }

    private var hostName: String {
        let name = store.host(id: hostID)?.name ?? ""
        return name.isEmpty ? L("未命名服务器") : name
    }
}
