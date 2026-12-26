import Foundation
import NIOCore
import NIOSSH

// MARK: - Shell handler

final class ShellHandler: ChannelDuplexHandler {
    typealias InboundIn = SSHChannelData
    typealias InboundOut = ByteBuffer
    typealias OutboundIn = ByteBuffer
    typealias OutboundOut = SSHChannelData

    private let cols: Int
    private let rows: Int
    private let onData: @Sendable (Data) -> Void
    private let onClose: @Sendable () -> Void
    private var closed = false

    init(
        cols: Int,
        rows: Int,
        onData: @escaping @Sendable (Data) -> Void,
        onClose: @escaping @Sendable () -> Void
    ) {
        self.cols = cols
        self.rows = rows
        self.onData = onData
        self.onClose = onClose
    }

    func channelActive(context: ChannelHandlerContext) {
        let pty = SSHChannelRequestEvent.PseudoTerminalRequest(
            wantReply: false,
            term: "xterm-256color",
            terminalCharacterWidth: cols,
            terminalRowHeight: rows,
            terminalPixelWidth: 0,
            terminalPixelHeight: 0,
            terminalModes: SSHTerminalModes([:])
        )
        context.triggerUserOutboundEvent(pty, promise: nil)
        context.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ShellRequest(wantReply: false),
            promise: nil
        )
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let data = unwrapInboundIn(data)
        guard case .byteBuffer(let buffer) = data.data else { return }
        if data.type == .channel || data.type == .stdErr {
            onData(Data(buffer.readableBytesView))
        }
    }

    func write(context: ChannelHandlerContext, data: NIOAny, promise: EventLoopPromise<Void>?) {
        let buffer = unwrapOutboundIn(data)
        let wrapped = SSHChannelData(type: .channel, data: .byteBuffer(buffer))
        context.write(wrapOutboundOut(wrapped), promise: promise)
    }

    func channelInactive(context: ChannelHandlerContext) {
        notifyClose()
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        notifyClose()
        context.close(promise: nil)
    }

    private func notifyClose() {
        guard !closed else { return }
        closed = true
        onClose()
    }
}

// MARK: - Terminal session

final class SSHTerminalSession: @unchecked Sendable {
    private let channel: Channel
    private let lock = NSLock()
    private var closed = false

    init(channel: Channel) {
        self.channel = channel
    }

    deinit {
        channel.close(promise: nil)
    }

    func write(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        var buffer = channel.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        channel.writeAndFlush(buffer, promise: nil)
    }

    func resize(cols: Int, rows: Int) {
        guard cols > 0, rows > 0 else { return }
        let request = SSHChannelRequestEvent.WindowChangeRequest(
            terminalCharacterWidth: cols,
            terminalRowHeight: rows,
            terminalPixelWidth: 0,
            terminalPixelHeight: 0
        )
        channel.triggerUserOutboundEvent(request, promise: nil)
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
    }
}

// MARK: - Opening a shell

extension SSHConnection {
    func openShell(
        cols: Int,
        rows: Int,
        onData: @escaping @Sendable (Data) -> Void,
        onClose: @escaping @Sendable () -> Void
    ) async throws -> SSHTerminalSession {
        let handler = try await sshHandler()
        let channelPromise = eventLoop.makePromise(of: Channel.self)

        eventLoop.execute {
            handler.createChannel(channelPromise, channelType: .session) { child, channelType in
                guard channelType == .session else {
                    return child.eventLoop.makeFailedFuture(SSHError.invalidChannel)
                }
                return child.eventLoop.makeCompletedFuture {
                    let shell = ShellHandler(
                        cols: cols,
                        rows: rows,
                        onData: onData,
                        onClose: onClose
                    )
                    try child.pipeline.syncOperations.addHandler(shell)
                }
            }
        }

        let child = try await channelPromise.futureResult.get()
        return SSHTerminalSession(channel: child)
    }
}
