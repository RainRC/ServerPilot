import Foundation
import NIOCore
import NIOPosix
import NIOSSH

// MARK: - GlueHandler (adapted from apple/swift-nio-ssh NIOSSHClient example, Apache 2.0)

final class GlueHandler {
    private var partner: GlueHandler?
    private var context: ChannelHandlerContext?
    private var pendingRead = false

    private init() {}

    static func matchedPair() -> (GlueHandler, GlueHandler) {
        let first = GlueHandler()
        let second = GlueHandler()
        first.partner = second
        second.partner = first
        return (first, second)
    }
}

extension GlueHandler {
    private func partnerWrite(_ data: NIOAny) {
        context?.write(data, promise: nil)
    }

    private func partnerFlush() {
        context?.flush()
    }

    private func partnerWriteEOF() {
        context?.close(mode: .output, promise: nil)
    }

    private func partnerCloseFull() {
        context?.close(promise: nil)
    }

    private func partnerBecameWritable() {
        if pendingRead {
            pendingRead = false
            context?.read()
        }
    }

    private var partnerWritable: Bool {
        context?.channel.isWritable ?? false
    }
}

extension GlueHandler: ChannelDuplexHandler {
    typealias InboundIn = NIOAny
    typealias OutboundIn = NIOAny
    typealias OutboundOut = NIOAny

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
        if context.channel.isWritable {
            partner?.partnerBecameWritable()
        }
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        self.context = nil
        self.partner = nil
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        partner?.partnerWrite(data)
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        partner?.partnerFlush()
    }

    func channelInactive(context: ChannelHandlerContext) {
        partner?.partnerCloseFull()
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let event = event as? ChannelEvent, case .inputClosed = event {
            partner?.partnerWriteEOF()
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        partner?.partnerCloseFull()
    }

    func channelWritabilityChanged(context: ChannelHandlerContext) {
        if context.channel.isWritable {
            partner?.partnerBecameWritable()
        }
    }

    func read(context: ChannelHandlerContext) {
        if let partner, partner.partnerWritable {
            context.read()
        } else {
            pendingRead = true
        }
    }
}

// MARK: - SSH wrapper (adapted from apple/swift-nio-ssh NIOSSHClient example, Apache 2.0)

final class SSHWrapperHandler: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let data = unwrapInboundIn(data)
        guard data.type == .channel, case .byteBuffer(let buffer) = data.data else {
            context.fireErrorCaught(SSHError.invalidChannel)
            return
        }
        context.fireChannelRead(wrapInboundOut(buffer))
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let buffer = unwrapOutboundIn(data)
        let wrapped = SSHChannelData(type: .channel, data: .byteBuffer(buffer))
        context.write(wrapOutboundOut(wrapped), promise: promise)
    }
}

final class ForwardErrorHandler: ChannelInboundHandler {
    typealias InboundIn = Any

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }
}

// MARK: - Forwarded connection registry

final class ForwardRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var channels: [Channel] = []

    func add(_ channel: Channel) {
        lock.lock()
        if !channels.contains(where: { $0 === channel }) {
            channels.append(channel)
        }
        lock.unlock()
    }

    func remove(_ channel: Channel) {
        lock.lock()
        channels.removeAll { $0 === channel }
        lock.unlock()
    }

    func closeAll() {
        lock.lock()
        let all = channels
        channels.removeAll()
        lock.unlock()
        for channel in all {
            channel.close(promise: nil)
        }
    }
}

// MARK: - One inbound TCP connection -> direct-tcpip channel

final class TCPForwardHandler: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    typealias InboundOut = ByteBuffer

    private let sshHandler: NIOSSHHandler
    private let sshEventLoop: EventLoop
    private let targetHost: String
    private let targetPort: Int
    private let registry: ForwardRegistry

    private var pending = ByteBuffer()
    private var child: Channel?
    private var glueReady = false

    init(
        sshHandler: NIOSSHHandler,
        sshEventLoop: EventLoop,
        targetHost: String,
        targetPort: Int,
        registry: ForwardRegistry
    ) {
        self.sshHandler = sshHandler
        self.sshEventLoop = sshEventLoop
        self.targetHost = targetHost
        self.targetPort = targetPort
        self.registry = registry
    }

    func channelActive(context: ChannelHandlerContext) {
        registry.add(context.channel)

        guard context.eventLoop === sshEventLoop else {
            context.fireErrorCaught(SSHError.invalidChannel)
            context.close(promise: nil)
            return
        }

        context.channel
            .setOption(ChannelOptions.allowRemoteHalfClosure, value: true)
            .whenFailure { _ in }

        let (ours, theirs) = GlueHandler.matchedPair()
        let childPromise = context.eventLoop.makePromise(of: Channel.self)
        let originator = context.channel.remoteAddress
            ?? (try! SocketAddress(ipAddress: "127.0.0.1", port: 0))
        let direct = SSHChannelType.DirectTCPIP(
            targetHost: targetHost,
            targetPort: targetPort,
            originatorAddress: originator
        )

        sshHandler.createChannel(childPromise, channelType: .directTCPIP(direct)) { child, channelType in
            guard case .directTCPIP = channelType else {
                return child.eventLoop.makeFailedFuture(SSHError.invalidChannel)
            }
            return child.eventLoop.makeCompletedFuture {
                try child.pipeline.syncOperations.addHandler(SSHWrapperHandler())
                try child.pipeline.syncOperations.addHandler(ours)
                try child.pipeline.syncOperations.addHandler(ForwardErrorHandler())
            }
        }

        childPromise.futureResult.whenComplete { [weak self] result in
            guard let self else { return }
            guard context.channel.isActive else {
                if case .success(let child) = result {
                    child.close(promise: nil)
                }
                return
            }

            switch result {
            case .success(let child):
                self.child = child
                do {
                    try context.channel.pipeline.syncOperations.addHandler(theirs)
                    self.glueReady = true
                    self.flushPending(context: context)
                } catch {
                    context.fireErrorCaught(error)
                    context.close(promise: nil)
                }
            case .failure(let error):
                context.fireErrorCaught(error)
                context.close(promise: nil)
            }
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let buffer = unwrapInboundIn(data)
        if glueReady {
            context.fireChannelRead(NIOAny(buffer))
        } else {
            pending.writeBytes(buffer.readableBytesView)
        }
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        if glueReady {
            context.fireChannelReadComplete()
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        registry.remove(context.channel)
        child?.close(promise: nil)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        child?.close(promise: nil)
        context.close(promise: nil)
    }

    private func flushPending(context: ChannelHandlerContext) {
        guard pending.readableBytes > 0 else { return }
        let buffer = pending
        pending.clear()
        context.fireChannelRead(NIOAny(buffer))
        context.fireChannelReadComplete()
    }
}

// MARK: - Port forwarder

final class PortForward: @unchecked Sendable {
    let localPort: Int

    var isActive: Bool {
        serverChannel.isActive
    }

    private let serverChannel: Channel
    private let registry: ForwardRegistry
    private let lock = NSLock()
    private var stopped = false

    private init(serverChannel: Channel, localPort: Int, registry: ForwardRegistry) {
        self.serverChannel = serverChannel
        self.localPort = localPort
        self.registry = registry
    }

    static func start(
        connection: SSHConnection,
        remoteHost: String,
        remotePort: Int,
        localPort: Int = 0
    ) async throws -> PortForward {
        let handler = try await connection.sshHandler()
        let registry = ForwardRegistry()
        let sshEventLoop = connection.eventLoop

        func makeBootstrap() -> ServerBootstrap {
            ServerBootstrap(group: connection.group)
                .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                .childChannelInitializer { inbound in
                    inbound.eventLoop.makeCompletedFuture {
                        let forward = TCPForwardHandler(
                            sshHandler: handler,
                            sshEventLoop: sshEventLoop,
                            targetHost: remoteHost,
                            targetPort: remotePort,
                            registry: registry
                        )
                        try inbound.pipeline.syncOperations.addHandler(forward)
                    }
                }
        }

        let server: Channel
        do {
            server = try await makeBootstrap().bind(host: "127.0.0.1", port: localPort).get()
        } catch {
            guard localPort != 0 else { throw error }
            server = try await makeBootstrap().bind(host: "127.0.0.1", port: 0).get()
        }

        guard let address = server.localAddress, let port = address.port, port > 0 else {
            server.close(promise: nil)
            throw SSHError.invalidChannel
        }

        return PortForward(serverChannel: server, localPort: port, registry: registry)
    }

    func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        lock.unlock()

        serverChannel.close(promise: nil)
        registry.closeAll()
    }

    deinit {
        serverChannel.close(promise: nil)
        registry.closeAll()
    }
}

extension SSHConnection {
    func startForward(
        remoteHost: String = "127.0.0.1",
        remotePort: Int,
        localPort: Int = 0
    ) async throws -> PortForward {
        try await PortForward.start(
            connection: self,
            remoteHost: remoteHost,
            remotePort: remotePort,
            localPort: localPort
        )
    }
}
