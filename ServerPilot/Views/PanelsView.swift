import SwiftUI

struct PanelsView: View {
    let host: Host
    let controller: ConnectionController

    @State private var showingEditor = false

    var body: some View {
        Group {
            if host.panels.isEmpty {
                ContentUnavailableView {
                    Label("没有面板", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text("点右上角「编辑」添加面板。")
                } actions: {
                    Button("添加面板") {
                        showingEditor = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                List {
                    Section("应用面板") {
                        ForEach(host.panels) { panel in
                            PanelRow(panel: panel, host: host, controller: controller)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") {
                    showingEditor = true
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            PanelEditorView(host: host)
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

            Button {
                revealed.toggle()
            } label: {
                Image(systemName: revealed ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(revealed ? "隐藏面板地址" : "显示面板地址")
        }
        .onAppear {
            revealed = false
        }
    }
}
