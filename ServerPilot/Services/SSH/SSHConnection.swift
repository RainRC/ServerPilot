import Foundation
import Crypto
import NIOCore
import NIOPosix
import NIOSSH

// MARK: - Errors

enum SSHError: LocalizedError, Sendable {
    case missingPassword
    case missingKey
    case hostKeyMismatch(expected: String, actual: String)
    case authenticationFailed
    case connectionClosed
    case connectionFailed(String)
    case timeout
    case invalidChannel
    case commandFailed(exitCode: Int32, stderr: String)

    var errorDescription: String? {
        switch self {
        case .missingPassword:
            return L("未找到该服务器的密码，请在编辑服务器中重新填写。")
        case .missingKey:
            return L("App 密钥不存在，请重新生成或改用密码登录。")
        case .hostKeyMismatch(let expected, let actual):
            return L("主机密钥不匹配。\n期望：%@\n实际：%@\n如果确认服务器已重装，请删除该服务器后重新添加。", expected, actual)
        case .authenticationFailed:
            return L("SSH 认证失败，请检查用户名、密码或密钥。")
        case .connectionClosed:
            return L("SSH 连接已关闭。")
        case .connectionFailed(let message):
            return message
        case .timeout:
            return L("操作超时。")
        case .invalidChannel:
            return L("无法创建 SSH 通道。")
        case .commandFailed(let exitCode, let stderr):
            return L("命令退出码 %d：%@", exitCode, stderr)
        }
    }
}

// MARK: - Credentials

enum SSHCredential: Sendable {
    case password(String)
    case privateKey(NIOSSHPrivateKey)
}

// MARK: - Command result

struct CommandResult: Sendable, Equatable {
    let command: String
    let stdout: String
    let stderr: String
    let exitCode: Int32?
    let timedOut: Bool
    let duration: TimeInterval
    let truncated: Bool

    var combinedOutput: String {
        if stdout.isEmpty { return stderr }
        if stderr.isEmpty { return stdout }
        return stdout + "\n\n" + stderr
    }
}

// MARK: - Host key fingerprint

enum SSHHostKeyFingerprint {
    static func fingerprint(for key: NIOSSHPublicKey) -> String {
        let openSSH = String(openSSHPublicKey: key)
        let parts = openSSH.split(separator: " ")
        guard parts.count >= 2, let blob = Data(base64Encoded: String(parts[1])) else {
            return openSSH
        }
        let digest = SHA256.hash(data: blob)
        let encoded = Data(digest).base64EncodedString()
        return "SHA256:" + encoded.trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }
}

// MARK: - Host key validation (TOFU)

final class HostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let expected: String?
    private let lock = NSLock()
    private var observed: String?

    init(expected: String?) {
        self.expected = expected
    }

    var observedFingerprint: String? {
        lock.lock()
        defer { lock.unlock() }
        return observed
    }

    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        let fingerprint = SSHHostKeyFingerprint.fingerprint(for: hostKey)

        lock.lock()
        observed = fingerprint
        let expected = self.expected
        lock.unlock()

        if let expected, !expected.isEmpty {
            if expected == fingerprint {
                validationCompletePromise.succeed(())
            } else {
                validationCompletePromise.fail(
                    SSHError.hostKeyMismatch(expected: expected, actual: fingerprint)
                )
            }
        } else {
            // TOFU: accept on first connection. The caller persists the fingerprint.
            validationCompletePromise.succeed(())
        }
    }
}

// MARK: - Authentication

final class StaticAuthDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    private let username: String
    private let credential: SSHCredential
    private var offered = false

    init(username: String, credential: SSHCredential) {
        self.username = username
        self.credential = credential
    }

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        guard !offered else {
            nextChallengePromise.fail(SSHError.authenticationFailed)
            return
        }

        switch credential {
        case .password(let password):
            guard availableMethods.contains(.password) else {
                nextChallengePromise.fail(SSHError.authenticationFailed)
                return
            }
            offered = true
            nextChallengePromise.succeed(
                NIOSSHUserAuthenticationOffer(
                    username: username,
                    serviceName: "",
                    offer: .password(.init(password: password))
                )
            )
        case .privateKey(let key):
            guard availableMethods.contains(.publicKey) else {
                nextChallengePromise.fail(SSHError.authenticationFailed)
                return
            }
            offered = true
            nextChallengePromise.succeed(
                NIOSSHUserAuthenticationOffer(
                    username: username,
                    serviceName: "",
                    offer: .privateKey(.init(privateKey: key))
                )
            )
        }
    }
}

// MARK: - Exec handler

final class ExecHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let command: String
    private let maxBytes: Int
    private let timeout: TimeInterval
    private let promise: EventLoopPromise<CommandResult>
    private let start = Date()

    private var stdout = ByteBuffer()
    private var stderr = ByteBuffer()
    private var exitStatus: Int32?
    private var finished = false
    private var truncated = false
    private var timeoutTask: Scheduled<Void>?
    private var exitFallbackTask: Scheduled<Void>?

    init(
        command: String,
        maxBytes: Int,
        timeout: TimeInterval,
        promise: EventLoopPromise<CommandResult>
    ) {
        self.command = command
        self.maxBytes = maxBytes
        self.timeout = timeout
        self.promise = promise
    }

    func handlerAdded(context: ChannelHandlerContext) {
        context.channel
            .setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
            .whenFailure { _ in }

        let nanoseconds = Int64(max(0.1, timeout) * 1_000_000_000)
        timeoutTask = context.eventLoop.scheduleTask(in: .nanoseconds(nanoseconds)) { [weak self] in
            self?.finish(context: context, timedOut: true)
        }
    }

    func channelActive(context: ChannelHandlerContext) {
        context.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ExecRequest(command: command, wantReply: false),
            promise: nil
        )
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let data = unwrapInboundIn(data)
        guard case .byteBuffer(let buffer) = data.data else { return }
        if data.type == .channel {
            append(buffer, to: &stdout)
        } else if data.type == .stdErr {
            append(buffer, to: &stderr)
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let status = event as? SSHChannelRequestEvent.ExitStatus {
            exitStatus = Int32(status.exitStatus)
            scheduleExitFallback(context: context)
        } else if event is SSHChannelRequestEvent.ExitSignal {
            exitStatus = -1
            scheduleExitFallback(context: context)
        }
        context.fireUserInboundEventTriggered(event)
    }

    func channelInactive(context: ChannelHandlerContext) {
        finish(context: context, timedOut: false)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        finish(context: context, timedOut: false)
        context.close(promise: nil)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        finish(context: context, timedOut: false)
    }

    private func scheduleExitFallback(context: ChannelHandlerContext) {
        exitFallbackTask?.cancel()
        exitFallbackTask = context.eventLoop.scheduleTask(in: .milliseconds(500)) { [weak self] in
            self?.finish(context: context, timedOut: false)
        }
    }

    private func append(_ buffer: ByteBuffer, to target: inout ByteBuffer) {
        guard !truncated else { return }
        let remaining = maxBytes - target.readableBytes
        guard remaining > 0 else {
            truncated = true
            return
        }
        if buffer.readableBytes <= remaining {
            target.writeBytes(buffer.readableBytesView)
        } else {
            target.writeBytes(buffer.readableBytesView.prefix(remaining))
            truncated = true
        }
    }

    private func finish(context: ChannelHandlerContext, timedOut: Bool) {
        guard !finished else { return }
        finished = true
        timeoutTask?.cancel()
        exitFallbackTask?.cancel()

        let result = CommandResult(
            command: command,
            stdout: String(decoding: stdout.readableBytesView, as: UTF8.self),
            stderr: String(decoding: stderr.readableBytesView, as: UTF8.self),
            exitCode: exitStatus,
            timedOut: timedOut,
            duration: Date().timeIntervalSince(start),
            truncated: truncated
        )
        promise.succeed(result)
        context.close(promise: nil)
    }
}

// MARK: - Connection

final class SSHConnection: @unchecked Sendable {
    let group: MultiThreadedEventLoopGroup
    let channel: Channel

    private(set) var hostKeyFingerprint: String = ""
    private let onClose: (@Sendable () -> Void)?
    private let lock = NSLock()
    private var closed = false

    var eventLoop: EventLoop { channel.eventLoop }

    private init(
        group: MultiThreadedEventLoopGroup,
        channel: Channel,
        onClose: (@Sendable () -> Void)?
    ) {
        self.group = group
        self.channel = channel
        self.onClose = onClose

        channel.closeFuture.whenComplete { [weak self] _ in
            self?.onClose?()
        }
    }

    static func connect(
        hostname: String,
        port: Int,
        username: String,
        credential: SSHCredential,
        expectedFingerprint: String?,
        onClose: (@Sendable () -> Void)? = nil
    ) async throws -> SSHConnection {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        let validator = HostKeyValidator(expected: expectedFingerprint)
        let auth = StaticAuthDelegate(username: username, credential: credential)

        let bootstrap = ClientBootstrap(group: group)
            .connectTimeout(.seconds(15))
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_KEEPALIVE), value: 1)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(IPPROTO_TCP), TCP_NODELAY), value: 1)
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let ssh = NIOSSHHandler(
                        role: .client(
                            .init(
                                userAuthDelegate: auth,
                                serverAuthDelegate: validator
                            )
                        ),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandler(ssh)
                }
            }

        var connection: SSHConnection?
        do {
            let channel = try await bootstrap.connect(host: hostname, port: port).get()
            let conn = SSHConnection(group: group, channel: channel, onClose: onClose)
            connection = conn

            // Opening a channel waits for authentication; `true` proves the session works.
            let result = try await conn.exec("true", timeout: 15)
            if result.timedOut {
                throw SSHError.timeout
            }
            if let exitCode = result.exitCode, exitCode != 0 {
                throw SSHError.commandFailed(exitCode: exitCode, stderr: result.stderr)
            }
            guard let fingerprint = validator.observedFingerprint else {
                throw SSHError.connectionClosed
            }
            conn.hostKeyFingerprint = fingerprint
            return conn
        } catch {
            if let connection {
                await connection.close()
            } else {
                try? await group.shutdownGracefully()
            }
            throw error
        }
    }

    func sshHandler() async throws -> NIOSSHHandler {
        try await channel.pipeline.handler(type: NIOSSHHandler.self).get()
    }

    func exec(
        _ command: String,
        timeout: TimeInterval = 30,
        maxBytes: Int = 512 * 1024
    ) async throws -> CommandResult {
        let handler = try await sshHandler()
        let resultPromise = eventLoop.makePromise(of: CommandResult.self)
        let channelPromise = eventLoop.makePromise(of: Channel.self)

        eventLoop.execute {
            handler.createChannel(channelPromise, channelType: .session) { child, channelType in
                guard channelType == .session else {
                    return child.eventLoop.makeFailedFuture(SSHError.invalidChannel)
                }
                return child.eventLoop.makeCompletedFuture {
                    let execHandler = ExecHandler(
                        command: command,
                        maxBytes: maxBytes,
                        timeout: timeout,
                        promise: resultPromise
                    )
                    try child.pipeline.syncOperations.addHandler(execHandler)
                }
            }
        }

        let child = try await channelPromise.futureResult.get()
        let result = try await resultPromise.futureResult.get()
        try? await child.close().get()
        return result
    }

    func close() async {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()

        try? await channel.close().get()
        try? await group.shutdownGracefully()
    }
}
