import SwiftUI

struct PanelsView: View {
    let host: Host
    let controller: ConnectionController

    var body: some View {
        Group {
            if host.panels.isEmpty {
                ContentUnavailableView(
                    "没有面板",
                    systemImage: "rectangle.on.rectangle",
                    description: Text("编辑服务器并选择模板即可获得预置面板。")
                )
            } else {
                List {
                    Section("应用面板") {
                        ForEach(host.panels) { panel in
                            NavigationLink {
                                PanelView(panel: panel, host: host, controller: controller)
                            } label: {
                                PanelRow(panel: panel, host: host)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PanelRow: View {
    let panel: Panel
    let host: Host

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: panel.symbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(panel.title)
                    .font(.subheadline.weight(.medium))
                Text(panel.subtitle(host: host))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
}
