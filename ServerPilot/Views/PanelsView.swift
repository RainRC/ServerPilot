import SwiftUI

struct PanelsView: View {
    let host: Host
    let controller: ConnectionController

    @Environment(HostStore.self) private var store
    @State private var activeSheet: PanelSheet?

    var body: some View {
        Group {
            if host.panels.isEmpty {
                ContentUnavailableView {
                    Label("没有面板", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text("点右上角「编辑」添加面板。")
                } actions: {
                    Button("添加面板") {
                        activeSheet = .editor
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    Section("应用面板") {
                        ForEach(host.panels) { panel in
                            PanelRow(panel: panel, host: host, controller: controller)
                                .contextMenu {
                                    Button {
                                        activeSheet = .edit(panel)
                                    } label: {
                                        Label("编辑名称和地址", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        delete(panel)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") {
                    activeSheet = .editor
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .editor:
                PanelEditorView(host: host)
            case .edit(let panel):
                PanelEditSheet(hostID: host.id, panel: panel)
            }
        }
    }

    private func delete(_ panel: Panel) {
        guard var updated = store.host(id: host.id) else { return }
        WebViewStore.shared.remove(key: "\(host.id.uuidString)-\(panel.id.uuidString)")
        updated.panels.removeAll { $0.id == panel.id }
        store.update(updated)
    }
}

enum PanelSheet: Identifiable {
    case editor
    case edit(Panel)

    var id: String {
        switch self {
        case .editor:
            return "editor"
        case .edit(let panel):
            return "edit-\(panel.id.uuidString)"
        }
    }
}

struct PanelRow: View {
    let panel: Panel
    let host: Host
    let controller: ConnectionController

    @State private var revealed = false

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink {
                PanelView(panel: panel, host: host, controller: controller)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: panel.symbol)
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(panel.title)
                            .font(.subheadline.weight(.medium))
                        PrivacyText(
                            text: panel.subtitle(host: host),
                            revealed: revealed,
                            mask: panel.maskedSubtitle(host: host),
                            font: .caption.monospaced(),
                            lineLimit: 1
                        )
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if panel.requiresTunnel {
                        Image(systemName: "lock.shield")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            if !panel.requiresTunnel {
                Button {
                    revealed.toggle()
                } label: {
                    Image(systemName: revealed ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealed ? "隐藏面板地址" : "显示面板地址")
            }
        }
        .onAppear {
            revealed = false
        }
    }
}
