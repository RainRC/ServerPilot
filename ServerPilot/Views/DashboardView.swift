import SwiftUI

struct DashboardView: View {
    let controller: ConnectionController

    @State private var showingRaw = false
    @AppStorage("statusPollingInterval") private var pollingInterval: Double = 30
    @State private var history: [DashboardSample] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if controller.lastError?.isEmpty == false {
                    connectionBanner
                }

                if let status = controller.status {
                    if !status.warnings.isEmpty {
                        warningsCard(status)
                    }
                    serverInfo(status)
                    overviewCard(status)
                    cpuCard(status)
                    memoryCard(status)
                    networkCard(status)
                    diskCard(status)
                    servicesCard(status)
                    containersCard(status)
                    checksCard(status)
                } else if controller.state == .connected {
                    ProgressView("正在读取状态…")
                        .padding(.top, 40)
                }

                connectionCard

                if let status = controller.status {
                    rawOutputButton(status)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .refreshable {
            await controller.refresh()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await controller.refresh() }
                } label: {
                    if controller.isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(controller.state != .connected || controller.isRefreshing)
            }
        }
        .sheet(isPresented: $showingRaw) {
            RawOutputView(
                title: "原始探针输出",
                output: controller.status?.rawOutput ?? "",
                stderr: controller.status?.stderr ?? "",
                hostname: controller.host.hostname,
                serverHostname: controller.status?.hostname ?? ""
            )
        }
        .task(id: pollingInterval) {
            let interval = Int(pollingInterval)
            guard interval > 0 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double(interval)))
                if Task.isCancelled { break }
                if case .connected = controller.state {
                    await controller.refresh()
                }
            }
        }
        .onAppear {
            appendSample()
        }
        .onChange(of: controller.status?.capturedAt) { _, _ in
            appendSample()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Overview")
                .font(.largeTitle.bold())
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionBanner: some View {
        Group {
            if let error = controller.lastError, !error.isEmpty {
                Text(
                    PrivacySanitizer.sanitize(
                        error,
                        hostname: controller.host.hostname,
                        serverHostname: controller.status?.hostname ?? ""
                    )
                )
                .font(.caption)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func serverInfo(_ status: ServerStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(status.osName.isEmpty ? status.kernel : status.osName)
                .font(.headline)
                .lineLimit(2)
            HStack {
                Label(status.uptimeText, systemImage: "clock")
                Spacer()
                PrivacyRevealText(
                    text: controller.host.hostname,
                    mask: MaskedHost.mask(controller.host.hostname),
                    font: .caption.monospaced()
                )
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionCard: some View {
        InfoCard("连接", systemImage: "network") {
            HStack(spacing: 12) {
                StatusDot(color: stateColor, size: 12)

                VStack(alignment: .leading, spacing: 3) {
                    Text(stateTitle)
                        .font(.subheadline.weight(.semibold))
                    if let error = controller.lastError, !error.isEmpty {
                        Text(
                            PrivacySanitizer.sanitize(
                                error,
                                hostname: controller.host.hostname,
                                serverHostname: controller.status?.hostname ?? ""
                            )
                        )
                        .font(.caption)
                        .lineLimit(4)
                        .foregroundStyle(.secondary)
                    }
                    if let fingerprint = controller.hostKeyFingerprint {
                        HStack(spacing: 4) {
                            Text("主机密钥")
                            PrivacyRevealText(
                                text: fingerprint,
                                mask: "SHA256:******",
                                font: .caption2.monospaced(),
                                lineLimit: 1,
                                minimumScaleFactor: 0.6
                            )
                        }
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                if case .connecting = controller.state {
                    ProgressView()
                } else if case .connected = controller.state {
                    Button("刷新") {
                        Task { await controller.refresh() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(controller.isRefreshing)
                } else {
                    Button("连接") {
                        Task { await controller.connect() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func warningsCard(_ status: ServerStatus) -> some View {
        InfoCard("日志告警", systemImage: "exclamationmark.triangle.fill") {
            VStack(spacing: 8) {
                ForEach(status.warnings) { warning in
                    HStack(spacing: 10) {
                        StatusDot(color: .orange)
                        Text("\(warning.container) · \(warning.kind) × \(warning.count)")
                            .font(.footnote)
                        Spacer()
                    }
                }
            }
        }
    }

    private func overviewCard(_ status: ServerStatus) -> some View {
        DashboardCard {
            VStack(spacing: 18) {
                HStack(spacing: 8) {
                    RingMetric(
                        title: "CPU",
                        value: "\(Int(status.cpuPercent.rounded()))%",
                        fraction: status.cpuPercent / 100,
                        color: .green
                    )
                    RingMetric(
                        title: "MEM",
                        value: "\(Int((status.memoryUsedPercent * 100).rounded()))%",
                        fraction: status.memoryUsedPercent,
                        color: .pink
                    )
                    DualRingMetric(
                        firstText: ServerStatus.formatBytes(status.diskReadTotalBytes),
                        secondText: ServerStatus.formatBytes(status.diskWriteTotalBytes),
                        firstValue: status.diskReadTotalBytes,
                        secondValue: status.diskWriteTotalBytes,
                        firstColor: .cyan,
                        secondColor: .green,
                        firstLabel: "RD",
                        secondLabel: "WR"
                    )
                    DualRingMetric(
                        firstText: ServerStatus.formatBytes(Double(primaryNetwork?.txBytes ?? 0)),
                        secondText: ServerStatus.formatBytes(Double(primaryNetwork?.rxBytes ?? 0)),
                        firstValue: Double(primaryNetwork?.txBytes ?? 0),
                        secondValue: Double(primaryNetwork?.rxBytes ?? 0),
                        firstColor: .cyan,
                        secondColor: .green,
                        firstLabel: "TX",
                        secondLabel: "RX"
                    )
                }

                Divider()

                HStack(alignment: .bottom, spacing: 8) {
                    HistoryBars(values: history.map(\.cpu), label: "5 MIN")
                        .frame(maxWidth: .infinity)
                    VerticalBar(fraction: status.swapUsedPercent, color: .orange, label: "SWAP")
                        .frame(width: 38)
                    VStack(alignment: .leading, spacing: 12) {
                        RateMetric(
                            label: "RD/s",
                            value: ServerStatus.formatBytes(status.diskReadBytesPerSec),
                            color: .cyan
                        )
                        RateMetric(
                            label: "WD/s",
                            value: ServerStatus.formatBytes(status.diskWriteBytesPerSec),
                            color: .green
                        )
                    }
                    .frame(width: 58)
                    VStack(alignment: .leading, spacing: 12) {
                        RateMetric(
                            label: "TX/s",
                            value: ServerStatus.formatBytes(primaryNetwork?.txRate ?? 0),
                            color: .cyan
                        )
                        RateMetric(
                            label: "RX/s",
                            value: ServerStatus.formatBytes(primaryNetwork?.rxRate ?? 0),
                            color: .green
                        )
                    }
                    .frame(width: 58)
                }
            }
        }
    }

    private func cpuCard(_ status: ServerStatus) -> some View {
        InfoCard("CPU", systemImage: "cpu") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(status.cpuCores) CORES")
                            .font(.headline)
                        Text(status.loadText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(alignment: .bottom, spacing: 8) {
                        LoadBar(value: status.load1, maxValue: loadMax(status), color: .red, label: "1m")
                        LoadBar(value: status.load5, maxValue: loadMax(status), color: .orange, label: "5m")
                        LoadBar(value: status.load15, maxValue: loadMax(status), color: .green, label: "15m")
                    }
                }

                HistoryBars(values: history.map(\.cpu), label: "5 MIN")

                HStack(spacing: 6) {
                    Text("\(Int(status.cpuPercent.rounded()))%")
                        .font(.title2.bold())
                        .monospacedDigit()
                    CPUStat(label: "USER", value: status.cpuUser, color: .red)
                    CPUStat(label: "SYS", value: status.cpuSystem, color: .orange)
                    CPUStat(label: "IOWAIT", value: status.cpuIowait, color: .purple)
                    CPUStat(label: "NICE", value: status.cpuNice, color: .blue)
                    CPUStat(label: "IDLE", value: status.cpuIdle, color: .green)
                }
            }
        }
    }

    private func memoryCard(_ status: ServerStatus) -> some View {
        InfoCard("MEMORY", systemImage: "memorychip") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ServerStatus.formatKB(status.memTotalKB))
                            .font(.title2.bold())
                        Text("物理内存")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    RingGauge(fraction: status.memoryUsedPercent, color: .pink) {
                        Text("\(Int((status.memoryUsedPercent * 100).rounded()))%")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(width: 64, height: 64)
                }

                HStack(spacing: 8) {
                    MemoryStat(label: "FREE", value: ServerStatus.formatKB(status.memFreeKB), color: .green)
                    MemoryStat(label: "USED", value: ServerStatus.formatKB(status.memoryUsedKB), color: .pink)
                    MemoryStat(label: "PAGE CACHE", value: ServerStatus.formatKB(status.pageCacheKB), color: .orange)
                }

                UsageBar(
                    title: "Swap",
                    detail: "\(ServerStatus.formatKB(status.swapUsedKB)) / \(ServerStatus.formatKB(status.swapTotalKB))",
                    fraction: status.swapUsedPercent,
                    tint: .orange
                )
            }
        }
    }

    private func networkCard(_ status: ServerStatus) -> some View {
        InfoCard("NETWORK", systemImage: "wifi") {
            if let iface = primaryNetwork {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        NetworkStat(label: "RETRANS", value: "\(status.networkRetrans)")
                        NetworkStat(label: "ACTIVE", value: "\(status.networkActiveOpens)")
                        NetworkStat(label: "PASSIVE", value: "\(status.networkPassiveOpens)")
                        NetworkStat(label: "FAILS", value: "\(status.networkFailedAttempts)")
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                            .foregroundStyle(.green)
                        Text(iface.name)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        PrivacyRevealText(
                            text: iface.address.isEmpty ? "—" : iface.address,
                            mask: iface.address.isEmpty ? "—" : iface.maskedAddress,
                            font: .caption.monospaced()
                        )
                    }

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                RateMetric(label: "RX/s", value: ServerStatus.formatBytes(iface.rxRate), color: .green)
                                RateMetric(label: "TX/s", value: ServerStatus.formatBytes(iface.txRate), color: .cyan)
                            }
                            HStack(spacing: 8) {
                                RateMetric(label: "RX", value: ServerStatus.formatBytes(Double(iface.rxBytes)), color: .green)
                                RateMetric(label: "TX", value: ServerStatus.formatBytes(Double(iface.txBytes)), color: .cyan)
                            }
                        }
                        Spacer()
                        DualRingGauge(
                            firstFraction: Double(iface.txBytes),
                            secondFraction: Double(iface.rxBytes),
                            firstColor: .cyan,
                            secondColor: .green
                        ) {
                            VStack(spacing: 0) {
                                Text(ServerStatus.formatBytes(Double(iface.txBytes)))
                                    .foregroundStyle(.cyan)
                                Text(ServerStatus.formatBytes(Double(iface.rxBytes)))
                                    .foregroundStyle(.green)
                            }
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        }
                        .frame(width: 64, height: 64)
                    }
                }
            } else {
                Text("没有网络接口信息")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func diskCard(_ status: ServerStatus) -> some View {
        InfoCard("DISK", systemImage: "internaldrive") {
            VStack(alignment: .leading, spacing: 14) {
                if let root = status.diskDevices.first(where: { $0.isRoot }) {
                    HStack {
                        Text("根目录")
                            .font(.headline)
                        Spacer()
                        Text("\(ServerStatus.formatKB(root.usedKB)) / \(ServerStatus.formatKB(root.sizeKB))")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                let devices = Array(status.diskDevices.prefix(6))
                if devices.isEmpty {
                    Text("没有磁盘信息")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 12) {
                        ForEach(devices) { disk in
                            DiskRow(disk: disk)
                        }
                    }
                }

                if status.diskDevices.count > devices.count {
                    Text("还有 \(status.diskDevices.count - devices.count) 个挂载点未显示")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                DiskIOStat(
                    readSpeed: ServerStatus.formatBytes(status.diskReadBytesPerSec),
                    writeSpeed: ServerStatus.formatBytes(status.diskWriteBytesPerSec),
                    readBytes: ServerStatus.formatBytes(status.diskReadTotalBytes),
                    writeBytes: ServerStatus.formatBytes(status.diskWriteTotalBytes),
                    readIOPS: String(format: "%.0f", status.diskReadIOPS),
                    writeIOPS: String(format: "%.0f", status.diskWriteIOPS),
                    readWait: String(format: "%.1f", status.diskReadWaitMS),
                    writeWait: String(format: "%.1f", status.diskWriteWaitMS)
                )
            }
        }
    }

    private func servicesCard(_ status: ServerStatus) -> some View {
        InfoCard("服务", systemImage: "gearshape.2") {
            if status.services.isEmpty {
                Text("没有服务信息")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(status.services) { service in
                        HStack {
                            StatusDot(color: service.color)
                            Text(service.name)
                                .font(.subheadline)
                            Spacer()
                            Text(service.state)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func containersCard(_ status: ServerStatus) -> some View {
        InfoCard("Docker 容器", systemImage: "shippingbox") {
            if status.containers.isEmpty {
                Text("没有容器信息")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(status.containers) { container in
                        HStack(alignment: .top, spacing: 10) {
                            StatusDot(color: container.isRunning ? .green : .red)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(container.name)
                                    .font(.subheadline.weight(.medium))
                                Text(container.image)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(container.status)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func checksCard(_ status: ServerStatus) -> some View {
        InfoCard("健康检查", systemImage: "heart.text.square") {
            if status.checks.isEmpty {
                Text("没有健康检查")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(status.checks) { check in
                        HStack {
                            StatusDot(color: check.level.color)
                            Text(check.name)
                                .font(.subheadline)
                            Spacer()
                            Text(check.label)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func rawOutputButton(_ status: ServerStatus) -> some View {
        VStack(spacing: 10) {
            if let exitCode = status.exitCode, exitCode != 0 {
                Label("探针退出码 \(exitCode)", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if status.timedOut {
                Label("探针超时", systemImage: "clock")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            Button {
                showingRaw = true
            } label: {
                Label("查看原始输出", systemImage: "doc.text")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var primaryNetwork: NetworkInterfaceStatus? {
        guard let status = controller.status else { return nil }
        return status.network.first(where: { $0.name != "lo" }) ?? status.network.first
    }

    private func loadMax(_ status: ServerStatus) -> Double {
        max(
            1,
            max(
                status.load1,
                max(
                    status.load5,
                    max(status.load15, Double(max(1, status.cpuCores)))
                )
            )
        )
    }

    private func appendSample() {
        guard let status = controller.status else { return }
        let sample = DashboardSample(
            date: status.capturedAt,
            cpu: min(1, max(0, status.cpuPercent / 100)),
            memory: status.memoryUsedPercent,
            diskRead: status.diskReadBytesPerSec,
            diskWrite: status.diskWriteBytesPerSec,
            netRx: primaryNetwork?.rxRate ?? 0,
            netTx: primaryNetwork?.txRate ?? 0
        )
        if let last = history.last, last.date == sample.date { return }
        history.append(sample)
        let cutoff = Date().addingTimeInterval(-300)
        history.removeAll { $0.date < cutoff }
        if history.count > 120 {
            history.removeFirst(history.count - 120)
        }
    }

    private var stateColor: Color {
        switch controller.state {
        case .connected: return .green
        case .connecting: return .orange
        case .failed: return .red
        case .disconnected: return .secondary
        }
    }

    private var stateTitle: String {
        switch controller.state {
        case .connected: return "已连接"
        case .connecting: return "连接中…"
        case .failed: return "连接失败"
        case .disconnected: return "未连接"
        }
    }
}
