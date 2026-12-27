import SwiftUI
import SwiftTerm
import Observation

@MainActor
@Observable
final class TerminalModel {
    var session: SSHTerminalSession?
    var errorMessage: String?
    var isStarting = false
    var isClosed = false
    var title = ""

    let terminalController = TerminalController()

    func start(controller: ConnectionController) async {
        guard session == nil, !isStarting else { return }
        isStarting = true
        errorMessage = nil
        isClosed = false

        do {
            let newSession = try await controller.openShell(
                cols: 80,
                rows: 24,
                onData: { [weak self] data in
                    _ = Task { @MainActor in
                        _ = self?.terminalController.feed(data)
                    }
                },
                onClose: { [weak self] in
                    _ = Task { @MainActor in
                        self?.session = nil
                        self?.isClosed = true
                    }
                }
            )

            if Task.isCancelled {
                await newSession.close()
                isStarting = false
                return
            }
            session = newSession
        } catch {
            errorMessage = error.localizedDescription
        }

        isStarting = false
    }

    func close() async {
        let current = session
        session = nil
        await current?.close()
    }
}

@MainActor
@Observable
final class TerminalController {
    @ObservationIgnored weak var view: TerminalView?

    func attach(_ view: TerminalView) {
        self.view = view
    }

    func detach() {
        view = nil
    }

    func feed(_ data: Data) {
        guard let view else { return }
        view.feed(byteArray: [UInt8](data)[...])
    }
}

@MainActor
struct TerminalTabView: View {
    let host: Host
    let controller: ConnectionController

    @State private var model = TerminalModel()

    var body: some View {
        Group {
            if let session = model.session {
                VStack(spacing: 0) {
                    HStack {
                        PrivacyRevealText(
                            text: "\(host.username)@\(host.hostname)",
                            mask: "\(host.username)@\(MaskedHost.mask(host.hostname))",
                            font: .caption.monospaced()
                        )
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(L("关闭")) {
                            Task { await model.close() }
                        }
                        .font(.caption)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.bar)

                    TerminalScreen(model: model, session: session)
                        .safeAreaInset(edge: .bottom) {
                            QuickKeysBar(session: session)
                        }
                }
            } else if model.isStarting {
                ProgressView(L("正在打开终端…"))
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "terminal")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(model.isClosed ? L("终端已断开") : L("SSH 终端"))
                        .font(.headline)
                    if let error = model.errorMessage {
                        Text(sanitize(error))
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    Button(L("连接终端")) {
                        Task { await model.start(controller: controller) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .task {
            await model.start(controller: controller)
        }
        .onDisappear {
            Task { await model.close() }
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
