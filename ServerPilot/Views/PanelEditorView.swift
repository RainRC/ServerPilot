import SwiftUI

struct PanelEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(HostStore.self) private var store

    private let hostID: UUID
    @State private var panels: [Panel]

    init(host: Host) {
        self.hostID = host.id
        _panels = State(initialValue: host.panels)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("面板") {
                    ForEach($panels) { $panel in
                        NavigationLink {
                            PanelFormView(panel: $panel)
                        } label: {
                            PanelEditorRow(panel: panel)
                        }
                    }
                    .onDelete { offsets in
                        panels.remove(atOffsets: offsets)
                    }
                    .onMove { source, destination in
                        panels.move(fromOffsets: source, toOffset: destination)
                    }
                }

                Section {
                    Button {
                        panels.append(
                            Panel(
                                title: "新面板",
                                symbol: "rectangle.on.rectangle",
                                mode: .publicPort(port: 80, path: "/")
                            )
                        )
                    } label: {
                        Label("添加面板", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("编辑面板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    EditButton()
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        guard var host = store.host(id: hostID) else {
            dismiss()
            return
        }
        host.panels = panels
        store.update(host)
        dismiss()
    }
}

struct PanelEditorRow: View {
    let panel: Panel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: panel.symbol)
                .font(.title3)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(panel.title)
                    .font(.subheadline.weight(.medium))
                Text(panel.modeDescription)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

struct PanelFormView: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var panel: Panel

    @State private var title: String
    @State private var symbol: String
    @State private var mode: Mode
    @State private var port: Int
    @State private var path: String

    enum Mode: String, CaseIterable, Identifiable {
        case publicPort
        case tunnel

        var id: String { rawValue }

        var title: String {
            switch self {
            case .publicPort: return "公网"
            case .tunnel: return "SSH 隧道"
            }
        }
    }

    init(panel: Binding<Panel>) {
        _panel = panel
        let value = panel.wrappedValue
        _title = State(initialValue: value.title)
        _symbol = State(initialValue: value.symbol)
        _path = State(initialValue: value.path)
        switch value.mode {
        case .publicPort(let port, _):
            _mode = State(initialValue: .publicPort)
            _port = State(initialValue: port)
        case .tunnel(let port, _):
            _mode = State(initialValue: .tunnel)
            _port = State(initialValue: port)
        }
    }

    var body: some View {
        Form {
            Section("基本") {
                TextField("标题", text: $title)
                TextField("图标（SF Symbol）", text: $symbol)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    Text("图标预览")
                    Spacer()
                    Image(systemName: symbol.isEmpty ? "rectangle.on.rectangle" : symbol)
                }
            }

            Section("访问方式") {
                Picker("方式", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                TextField("端口", value: $port, format: .number)
                    .keyboardType(.numberPad)

                TextField("路径", text: $path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .navigationTitle("面板")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") {
                    apply()
                    dismiss()
                }
            }
        }
    }

    private func apply() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPath = PresetImporter.normalizedPath(path)

        panel.title = trimmedTitle.isEmpty ? "未命名面板" : trimmedTitle
        panel.symbol = trimmedSymbol.isEmpty ? "rectangle.on.rectangle" : trimmedSymbol

        switch mode {
        case .publicPort:
            panel.mode = .publicPort(
                port: min(65535, max(1, port)),
                path: normalizedPath
            )
        case .tunnel:
            panel.mode = .tunnel(
                remotePort: min(65535, max(1, port)),
                path: normalizedPath
            )
        }
    }
}
