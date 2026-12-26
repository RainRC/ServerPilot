import SwiftUI

struct HostHomeView: View {
    let host: Host

    @Environment(ConnectionPool.self) private var pool
    @State private var controller: ConnectionController?
    @State private var showingDisconnect = false

    var body: some View {
        Group {
            if let controller {
                TabView {
                    DashboardView(controller: controller)
                        .tabItem {
                            Label("状态", systemImage: "gauge")
                        }

                    PanelsView(host: host, controller: controller)
                        .tabItem {
                            Label("面板", systemImage: "rectangle.on.rectangle")
                        }

                    ActionsView(host: host, controller: controller)
                        .tabItem {
                            Label("操作", systemImage: "bolt")
                        }

                    TerminalTabView(host: host, controller: controller)
                        .tabItem {
                            Label("终端", systemImage: "terminal")
                        }
                }
            } else {
                ProgressView("准备连接…")
            }
        }
        .navigationTitle(host.name)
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
                        Label("重新连接", systemImage: "arrow.clockwise")
                    }

                    Button(role: .destructive) {
                        showingDisconnect = true
                    } label: {
                        Label("断开连接", systemImage: "xmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            "断开 SSH 连接？",
            isPresented: $showingDisconnect,
            titleVisibility: .visible
        ) {
            Button("断开", role: .destructive) {
                Task { await controller?.disconnect() }
            }
            Button("取消", role: .cancel) {}
        }
        .onAppear {
            if controller == nil {
                controller = pool.controller(for: host)
            }
            if let controller {
                Task { await controller.connectIfNeeded() }
            }
        }
    }
}
