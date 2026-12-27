import SwiftUI

struct HostCard: View {
    let host: Host
    let controller: ConnectionController

    @State private var history: [DashboardSample] = []

    var body: some View {
        DashboardCard {
            VStack(alignment: .leading, spacing: 14) {
                header

                if let status = controller.status {
                    metrics(status)
                } else if controller.state == .connected {
                    ProgressView(L("正在读取状态…"))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
                } else if case .failed(let message) = controller.state {
                    Text(
                        PrivacySanitizer.sanitize(
                            message,
                            hostname: host.hostname,
                            serverHostname: controller.status?.hostname ?? ""
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
                } else {
                    Text(L("等待连接…"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 20)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(host.name.isEmpty ? L("未命名服务器") : host.name)
                    .font(.title3.bold())
                    .lineLimit(1)
                Text("\(host.username)@\(MaskedHost.mask(host.hostname)):\(host.port)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 5) {
                StatusDot(color: stateColor, size: 7)
                Text(stateTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metrics(_ status: ServerStatus) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                RingMetric(
                    title: L("CPU"),
                    value: "\(Int(status.cpuPercent.rounded()))%",
                    fraction: status.cpuPercent / 100,
                    color: .green
                )
                RingMetric(
                    title: L("内存"),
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
                HistoryBars(values: history.map(\.cpu), label: L("5 分钟"))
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

            if let service = status.services.first {
                HStack(spacing: 8) {
                    StatusDot(color: service.color, size: 8)
                    Text(service.name)
                        .font(.headline)
                    Spacer()
                    Image(systemName: "gearshape")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var primaryNetwork: NetworkInterfaceStatus? {
        guard let status = controller.status else { return nil }
        return status.network.first(where: { $0.name != "lo" }) ?? status.network.first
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
        case .connected: return L("已连接")
        case .connecting: return L("连接中…")
        case .failed: return L("连接失败")
        case .disconnected: return L("未连接")
        }
    }
}
