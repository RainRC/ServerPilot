import Foundation
import Observation

@MainActor
@Observable
final class ConnectionController {
    enum State: Equatable {
        case disconnected
        case connecting
        case connected
        case failed(String)
    }

    private(set) var host: Host
    private(set) var state: State = .disconnected
    private(set) var status: ServerStatus?
    private(set) var lastError: String?
    private(set) var isRefreshing = false
    private(set) var hostKeyFingerprint: String?

    private var connection: SSHConnection?
    private var forwards: [String: PortForward] = [:]
    private var generation = 0
    private var connectTask: Task<Void, Never>?

    init(host: Host) {
        self.host = host
    }

    func updateHost(_ host: Host) {
        self.host = host
    }

    func connectIfNeeded() async {
        if case .connected = state { return }
        await connect()
    }

    func connect() async {
        if case .connected = state { return }
        if let connectTask {
            await connectTask.value
            return
        }

        let gen = generation
        let task = Task { @MainActor [weak self] in
            _ = await self?.performConnect(generation: gen)
        }
        connectTask = task
        await task.value
        connectTask = nil
    }

    private func performConnect(generation gen: Int) async {
        guard gen == generation else { return }
        clearForwards()
        state = .connecting
        lastError = nil

        do {
            let credential = try loadCredential()
            let storedFingerprint = KeychainStore.getString(account: KeychainStore.hostKeyAccount(for: host.id))
            let expected = (storedFingerprint?.isEmpty == false) ? storedFingerprint : nil

            let conn = try await SSHConnection.connect(
                hostname: host.hostname,
                port: host.port,
                username: host.username,
                credential: credential,
                expectedFingerprint: expected,
                onClose: { [weak self] in
                    _ = Task { @MainActor in
                        self?.connectionClosed(generation: gen)
                    }
                }
            )

            guard gen == generation else {
                await conn.close()
                return
            }
            guard conn.channel.isActive else {
                await conn.close()
                throw SSHError.connectionClosed
            }

            connection = conn
            hostKeyFingerprint = conn.hostKeyFingerprint
            if expected == nil {
                try? KeychainStore.setString(
                    conn.hostKeyFingerprint,
                    account: KeychainStore.hostKeyAccount(for: host.id)
                )
            }
            state = .connected
            await refresh()
        } catch {
            guard gen == generation else { return }
            clearForwards()
            connection = nil
            state = .failed(error.localizedDescription)
            lastError = error.localizedDescription
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let conn = try await currentConnection()
            let script = ProbeScript.build(host: host)
            let result = try await conn.exec(script, timeout: 35)
            let parsed = ProbeParser.parse(
                result.stdout,
                exitCode: result.exitCode,
                stderr: result.stderr,
                duration: result.duration,
                timedOut: result.timedOut
            )
            status = parsed
            if result.timedOut {
                lastError = L("状态探针超时，显示的是不完整数据。")
            } else {
                lastError = nil
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func run(
        _ command: String,
        timeout: TimeInterval = 60,
        maxBytes: Int = 512 * 1024
    ) async throws -> CommandResult {
        let conn = try await currentConnection()
        do {
            return try await conn.exec(command, timeout: timeout, maxBytes: maxBytes)
        } catch {
            lastError = error.localizedDescription
            if case .connected = state {
                state = .failed(error.localizedDescription)
                clearForwards()
                let old = connection
                connection = nil
                if let old {
                    Task { await old.close() }
                }
            }
            throw error
        }
    }

    func startForward(remotePort: Int, remoteHost: String = "127.0.0.1") async throws -> PortForward {
        let conn = try await currentConnection()
        let key = "\(remoteHost):\(remotePort)"
        if let existing = forwards[key], existing.isActive {
            return existing
        }
        let forward = try await conn.startForward(
            remoteHost: remoteHost,
            remotePort: remotePort,
            localPort: preferredLocalPort(for: remotePort)
        )
        forwards[key] = forward
        return forward
    }

    func openShell(
        cols: Int,
        rows: Int,
        onData: @escaping @Sendable (Data) -> Void,
        onClose: @escaping @Sendable () -> Void
    ) async throws -> SSHTerminalSession {
        let conn = try await currentConnection()
        return try await conn.openShell(cols: cols, rows: rows, onData: onData, onClose: onClose)
    }

    func disconnect() async {
        generation += 1
        connectTask = nil
        state = .disconnected
        status = nil
        lastError = nil
        clearForwards()
        let conn = connection
        connection = nil
        await conn?.close()
    }

    private func currentConnection() async throws -> SSHConnection {
        if case .connected = state, let connection {
            return connection
        }
        if let connectTask {
            await connectTask.value
        }
        if case .connected = state, let connection {
            return connection
        }
        await connect()
        if case .connected = state, let connection {
            return connection
        }
        throw SSHError.connectionFailed(lastError ?? L("无法连接服务器"))
    }

    private func loadCredential() throws -> SSHCredential {
        switch host.auth {
        case .password:
            guard let password = KeychainStore.getString(account: KeychainStore.passwordAccount(for: host.id)),
                  !password.isEmpty else {
                throw SSHError.missingPassword
            }
            return .password(password)
        case .key:
            return try AppKey.credential()
        }
    }

    private func connectionClosed(generation gen: Int) {
        guard gen == generation else { return }
        guard case .connected = state else { return }
        let old = connection
        connection = nil
        state = .disconnected
        lastError = L("连接已断开")
        clearForwards()
        if let old {
            Task { await old.close() }
        }
    }

    private func clearForwards() {
        for forward in forwards.values {
            forward.stop()
        }
        forwards.removeAll()
    }

    private func preferredLocalPort(for remotePort: Int) -> Int {
        17000 + (remotePort % 10000)
    }
}
