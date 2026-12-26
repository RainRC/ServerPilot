import SwiftUI

struct DashboardView: View {
    let controller: ConnectionController

    @State private var showingRaw = false
    @AppStorage("statusPollingInterval") private var pollingInterval: Double = 30

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                connectionCard

                if let status = controller.status {
                    if !status.warnings.isEmpty {
                        warningsCard(status)
                    }
                    overviewCard(status)
                    cpuCard(status)
                    memoryCard(status)
                    diskCard(status)
                    servicesCard(status)
                    containersCard(status)
                    checksCard(status)
                    rawOutputButton(status)
                } else if controller.state == .connected {
                    ProgressView("正在读取状态…")
                        .padding(.top, 40)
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
        InfoCard("概览", systemImage: "gauge") {
            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                alignment: .leading,
                spacing: 14
            ) {
                Metric(title: "运行时间", value: status.uptimeText)
                Metric(title: "负载", value: status.loadText)
                Metric(
                    title: "主机名",
                    value: status.hostname.isEmpty ? "—" : status.hostname,
                    mask: status.hostname.isEmpty ? "—" : MaskedHost.mask(status.hostname)
                )
                Metric(title: "内核", value: status.kernel.isEmpty ? "—" : status.kernel)
            }
        }
    }

    private func cpuCard(_ status: ServerStatus) -> some View {
        InfoCard("CPU", systemImage: "cpu") {
            UsageBar(
                title: "占用率",
                detail: String(format: "%.1f%%", status.cpuPercent),
                fraction: status.cpuPercent / 100,
                tint: status.cpuPercent > 90 ? .red : .accentColor
            )
        }
    }

    private func memoryCard(_ status: ServerStatus) -> some View {
        InfoCard("内存", systemImage: "memorychip") {
            UsageBar(
                title: "物理内存",
                detail: "\(ServerStatus.formatKB(status.memoryUsedKB)) / \(ServerStatus.formatKB(status.memTotalKB))",
                fraction: status.memoryUsedPercent,
                tint: status.memoryUsedPercent > 0.85 ? .red : .accentColor
            )
            UsageBar(
                title: "Swap",
                detail: "\(ServerStatus.formatKB(status.swapUsedKB)) / \(ServerStatus.formatKB(status.swapTotalKB))",
                fraction: status.swapUsedPercent,
                tint: .orange
            )
        }
    }

    private func diskCard(_ status: ServerStatus) -> some View {
        InfoCard("磁盘", systemImage: "internaldrive") {
            UsageBar(
                title: "/",
                detail: "\(ServerStatus.formatKB(status.diskUsedKB)) / \(ServerStatus.formatKB(status.diskTotalKB))",
                fraction: status.diskUsedPercent,
                tint: status.diskUsedPercent > 0.85 ? .red : .accentColor
            )
            if status.diskAvailKB > 0 {
                Text("可用 \(ServerStatus.formatKB(status.diskAvailKB))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
