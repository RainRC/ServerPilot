import SwiftUI

struct ActionsView: View {
    let host: Host
    let controller: ConnectionController

    @State private var pendingAction: ServerAction?
    @State private var runningAction: ServerAction?
    @State private var showingCustom = false

    var body: some View {
        List {
            ForEach(ServerAction.Kind.allCases, id: \.self) { kind in
                let actions = host.actions.filter { $0.kind == kind }
                if !actions.isEmpty {
                    Section(kind.title) {
                        ForEach(actions) { action in
                            Button {
                                pendingAction = action
                            } label: {
                                ActionRow(
                                    action: action,
                                    subtitle: sanitize(
                                        action.subtitle.isEmpty ? action.command : action.subtitle
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Section {
                Button {
                    showingCustom = true
                } label: {
                    Label(L("运行自定义命令"), systemImage: "terminal")
                }
            } footer: {
                Text(L("命令以 %@ 身份执行。危险操作请先确认。", "\(host.username)@\(MaskedHost.mask(host.hostname))"))
            }
        }
        .confirmationDialog(
            pendingAction.map { L("执行「%@」？", $0.title) } ?? L("确认执行？"),
            isPresented: Binding(
                get: { pendingAction != nil },
                set: { if !$0 { pendingAction = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingAction
        ) { action in
            Button(
                action.kind == .normal ? L("执行") : L("确认执行"),
                role: action.kind == .normal ? nil : .destructive
            ) {
                runningAction = action
                pendingAction = nil
            }
            Button(L("取消"), role: .cancel) {
                pendingAction = nil
            }
        } message: { action in
            Text(sanitize(action.command))
        }
        .sheet(item: $runningAction) { action in
            ActionRunnerView(action: action, controller: controller)
        }
        .sheet(isPresented: $showingCustom) {
            CustomCommandView(controller: controller)
        }
    }

    private func sanitize(_ text: String) -> String {
        PrivacySanitizer.sanitize(
            text,
            hostname: host.hostname,
            serverHostname: controller.status?.hostname ?? ""
        )
    }
}

struct ActionRow: View {
    let action: ServerAction
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: action.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(action.kind.color)
                .frame(width: 34, height: 34)
                .background(action.kind.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 3) {
                Text(action.title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}
