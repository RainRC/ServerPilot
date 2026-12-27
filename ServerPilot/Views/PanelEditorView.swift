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
                Section(L("面板")) {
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
                                title: L("新面板"),
                                symbol: "rectangle.on.rectangle",
                                mode: .publicPort(port: 80, path: "/")
                            )
                        )
                    } label: {
                        Label(L("添加面板"), systemImage: "plus")
                    }
                }
            }
            .navigationTitle(L("编辑面板"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) {
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    EditButton()
                    Button(L("保存")) {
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
        let oldIDs = Set(host.panels.map(\.id))
        let newIDs = Set(panels.map(\.id))
        for id in oldIDs.subtracting(newIDs) {
            WebViewStore.shared.remove(key: "\(hostID.uuidString)-\(id.uuidString)")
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
    var onApply: (Panel) -> Void = { _ in }
    var navigationTitle: String = L("面板设置")

    @State private var title: String
    @State private var symbol: String
    @State private var mode: Mode
    @State private var port: Int
    @State private var path: String
    @State private var urlString: String
    @State private var tokenCommand: String

    enum Mode: String, CaseIterable, Identifiable {
        case publicPort
        case tunnel
        case customURL

        var id: String { rawValue }

        var title: String {
            switch self {
            case .publicPort: return L("公网")
            case .tunnel: return L("SSH 隧道")
            case .customURL: return L("自定义 URL")
            }
        }
    }

    init(
        panel: Binding<Panel>,
        onApply: @escaping (Panel) -> Void = { _ in },
        navigationTitle: String = L("面板设置")
    ) {
        _panel = panel
        self.onApply = onApply
        self.navigationTitle = navigationTitle
        let value = panel.wrappedValue
        _title = State(initialValue: value.title)
        _symbol = State(initialValue: value.symbol)
        _path = State(initialValue: value.path)
        _tokenCommand = State(initialValue: value.tokenCommand ?? "")
        switch value.mode {
        case .publicPort(let port, _):
            _mode = State(initialValue: .publicPort)
            _port = State(initialValue: port)
            _urlString = State(initialValue: "")
        case .tunnel(let port, _):
            _mode = State(initialValue: .tunnel)
            _port = State(initialValue: port)
            _urlString = State(initialValue: "")
        case .customURL(let url):
            _mode = State(initialValue: .customURL)
            _port = State(initialValue: 80)
            _urlString = State(initialValue: url)
        }
    }

    var body: some View {
        Form {
            Section(L("基本")) {
                TextField(L("标题"), text: $title)
                TextField(L("图标（SF Symbol）"), text: $symbol)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    Text(L("图标预览"))
                    Spacer()
                    Image(systemName: symbol.isEmpty ? "rectangle.on.rectangle" : symbol)
                }
            }

            Section(L("访问方式")) {
                Picker(L("方式"), selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)

                if mode == .customURL {
                    TextField(L("URL"), text: $urlString)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if !isValidURL {
                        Text(L("请输入有效的 http/https URL"))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Text(L("例如：http://example.com:8080/panel/"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    TextField(L("端口"), value: $port, format: .number)
                        .keyboardType(.numberPad)

                    TextField(L("路径（可含 ?token=...）"), text: $path)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if mode == .publicPort {
                        Text(L("使用服务器地址 + 端口 + 路径。"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L("地址：http://<服务器地址>:%d%@", port, PresetImporter.normalizedPath(path)))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L("通过 SSH 转发到服务器上的 127.0.0.1:端口 + 路径。"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(L("目标：http://127.0.0.1:%d%@", port, PresetImporter.normalizedPath(path)))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Text(L("需要 token 时，可写 /webui?token=xxxx，打开面板会直接带上查询参数。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField(L("动态地址命令（可选）"), text: $tokenCommand, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.caption.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Text(L("打开面板前执行，输出中的第一个 http(s) URL 的 path/query 会用于面板地址；适合 token 每次启动都会变化的服务。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("完成")) {
                    apply()
                    onApply(panel)
                    dismiss()
                }
                .disabled(mode == .customURL && !isValidURL)
            }
        }
    }

    private var isValidURL: Bool {
        let value = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    private func apply() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedPath = PresetImporter.normalizedPath(path)

        let trimmedCommand = tokenCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        panel.title = trimmedTitle.isEmpty ? L("未命名面板") : trimmedTitle
        panel.symbol = trimmedSymbol.isEmpty ? "rectangle.on.rectangle" : trimmedSymbol
        panel.tokenCommand = trimmedCommand.isEmpty ? nil : trimmedCommand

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
        case .customURL:
            panel.mode = .customURL(urlString.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

struct PanelEditSheet: View {
    let hostID: UUID
    let isNew: Bool

    @Environment(HostStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel

    init(hostID: UUID, panel: Panel, isNew: Bool = false) {
        self.hostID = hostID
        self.isNew = isNew
        _panel = State(initialValue: panel)
    }

    var body: some View {
        NavigationStack {
            PanelFormView(
                panel: $panel,
                onApply: { edited in
                    save(edited)
                },
                navigationTitle: isNew ? L("添加面板") : L("编辑面板")
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) {
                        dismiss()
                    }
                }
            }
        }
    }

    private func save(_ edited: Panel) {
        guard var host = store.host(id: hostID) else { return }
        if let index = host.panels.firstIndex(where: { $0.id == edited.id }) {
            host.panels[index] = edited
        } else {
            host.panels.append(edited)
        }
        store.update(host)
    }
}
