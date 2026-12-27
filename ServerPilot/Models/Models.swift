import Foundation

// MARK: - Host

enum AuthMethod: String, Codable, CaseIterable, Identifiable, Hashable {
    case password
    case key

    var id: String { rawValue }

    var title: String {
        switch self {
        case .password: return L("密码")
        case .key: return L("App 密钥")
        }
    }
}

struct Host: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var hostname: String
    var port: Int = 22
    var username: String = "root"
    var auth: AuthMethod = .password
    var panels: [Panel] = []
    var actions: [ServerAction] = []
    var services: [String] = []
    var checks: [HealthCheck] = []
    var note: String = ""

    init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String = "root",
        auth: AuthMethod = .password,
        panels: [Panel] = [],
        actions: [ServerAction] = [],
        services: [String] = [],
        checks: [HealthCheck] = [],
        note: String = ""
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.auth = auth
        self.panels = panels
        self.actions = actions
        self.services = services
        self.checks = checks
        self.note = note
    }

    static func makeEmpty() -> Host {
        Host(name: "", hostname: "", port: 22, username: "root")
    }
}

// MARK: - Panels

struct Panel: Identifiable, Codable, Hashable {
    enum Mode: Codable, Hashable {
        case publicPort(port: Int, path: String)
        case tunnel(remotePort: Int, path: String)
        case customURL(String)
    }

    var id: UUID = UUID()
    var title: String
    var symbol: String
    var mode: Mode
    var tokenCommand: String? = nil

    var requiresTunnel: Bool {
        if case .tunnel = mode { return true }
        return false
    }

    var remotePort: Int? {
        if case .tunnel(let port, _) = mode { return port }
        return nil
    }

    var path: String {
        switch mode {
        case .publicPort(_, let path), .tunnel(_, let path):
            return path
        case .customURL(let value):
            return URL(string: value)?.path ?? "/"
        }
    }

    private var pathWithoutQuery: String {
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        return String(parts[0])
    }

    var modeDescription: String {
        switch mode {
        case .publicPort(let port, _):
            return L("公网") + " :\(port)\(pathWithoutQuery)"
        case .tunnel(let port, _):
            return L("SSH 隧道") + " → 127.0.0.1:\(port)\(pathWithoutQuery)"
        case .customURL:
            return L("自定义 URL")
        }
    }

    func url(host: Host, localPort: Int?, pathOverride: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        switch mode {
        case .publicPort(let port, let path):
            components.host = host.hostname
            components.port = port
            applyPath(pathOverride ?? path, to: &components)
        case .tunnel(_, let path):
            guard let localPort else { return nil }
            components.host = "127.0.0.1"
            components.port = localPort
            applyPath(pathOverride ?? path, to: &components)
        case .customURL(let value):
            if let pathOverride, var custom = URLComponents(string: value) {
                applyPath(pathOverride, to: &custom)
                return custom.url
            }
            return URL(string: value)
        }
        return components.url
    }

    func subtitle(host: Host) -> String {
        switch mode {
        case .publicPort(let port, _):
            return "http://\(host.hostname):\(port)"
        case .tunnel(let port, _):
            return L("SSH 隧道") + " → 127.0.0.1:\(port)"
        case .customURL(let value):
            guard let url = URL(string: value), let host = url.host else {
                return value
            }
            var components = URLComponents()
            components.scheme = url.scheme
            components.host = host
            components.port = url.port
            return components.string ?? value
        }
    }

    func maskedSubtitle(host: Host) -> String {
        switch mode {
        case .publicPort(let port, _):
            return "http://\(MaskedHost.mask(host.hostname)):\(port)"
        case .tunnel(let port, _):
            return L("SSH 隧道") + " → 127.0.0.1:\(port)"
        case .customURL(let value):
            guard let url = URL(string: value), let host = url.host else {
                return value
            }
            var components = URLComponents()
            components.scheme = url.scheme
            components.host = MaskedHost.mask(host)
            components.port = url.port
            return components.string ?? value
        }
    }

    private func applyPath(_ raw: String, to components: inout URLComponents) {
        let parts = raw.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var pathPart = String(parts[0])
        if !pathPart.hasPrefix("/") {
            pathPart = "/" + pathPart
        }
        components.path = pathPart
        if parts.count > 1 {
            components.query = String(parts[1])
        }
    }

}

// MARK: - Actions

struct ServerAction: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Hashable {
        case normal
        case caution
        case danger

        var title: String {
            switch self {
            case .normal: return L("只读")
            case .caution: return L("会中断服务")
            case .danger: return L("危险操作")
            }
        }
    }

    var id: UUID = UUID()
    var title: String
    var subtitle: String
    var symbol: String
    var command: String
    var kind: Kind
    var timeout: TimeInterval

    init(
        id: UUID = UUID(),
        title: String,
        subtitle: String = "",
        symbol: String,
        command: String,
        kind: Kind = .caution,
        timeout: TimeInterval = 60
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.command = command
        self.kind = kind
        self.timeout = timeout
    }

}

// MARK: - Health checks

struct HealthCheck: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var url: String

}

// MARK: - Probe result

struct ServiceStatus: Identifiable, Equatable, Sendable {
    var name: String
    var state: String

    var id: String { name }

    var isActive: Bool { state == "active" }
    var isTransitioning: Bool { state == "activating" || state == "deactivating" || state == "reloading" }
}

struct ContainerStatus: Identifiable, Equatable, Sendable {
    var name: String
    var state: String
    var status: String
    var image: String

    var id: String { name }

    var isRunning: Bool { state.lowercased() == "running" }
}

struct CheckStatus: Identifiable, Equatable, Sendable {
    var name: String
    var code: Int

    var id: String { name }

    enum Level: Equatable, Sendable {
        case ok
        case auth
        case warning
        case down
    }

    var level: Level {
        if code == 0 { return .down }
        if (200...399).contains(code) { return .ok }
        if code == 401 || code == 403 { return .auth }
        if code >= 500 { return .down }
        return .warning
    }
}

struct WarningItem: Identifiable, Equatable, Sendable {
    var container: String
    var kind: String
    var count: Int

    var id: String { "\(container)|\(kind)" }
}

struct DiskStatus: Identifiable, Equatable, Sendable {
    var device: String
    var mountPoint: String
    var filesystem: String
    var sizeKB: Int
    var usedKB: Int
    var availKB: Int
    var usedPercent: Double
    var isRoot: Bool

    var id: String { "\(device)|\(mountPoint)" }
}

struct NetworkInterfaceStatus: Identifiable, Equatable, Sendable {
    var name: String
    var address: String
    var rxBytes: Int64
    var txBytes: Int64
    var rxRate: Double
    var txRate: Double
    var rxPackets: Int64
    var txPackets: Int64
    var rxErrors: Int64
    var txErrors: Int64
    var rxDrops: Int64
    var txDrops: Int64

    var id: String { name }

    var maskedAddress: String {
        guard !address.isEmpty else { return "" }
        let parts = address.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let ip = String(parts[0])
        let masked = MaskedHost.mask(ip)
        if parts.count > 1 {
            return "\(masked)/\(parts[1])"
        }
        return masked
    }
}

struct ServerStatus: Equatable, Sendable {
    var capturedAt: Date = Date()
    var hostname: String = ""
    var kernel: String = ""
    var uptimeSeconds: Double = 0
    var load1: Double = 0
    var load5: Double = 0
    var load15: Double = 0
    var cpuPercent: Double = 0
    var cpuCores: Int = 0
    var cpuUser: Double = 0
    var cpuNice: Double = 0
    var cpuSystem: Double = 0
    var cpuIowait: Double = 0
    var cpuIdle: Double = 0
    var cpuSteal: Double = 0
    var memTotalKB: Int = 0
    var memFreeKB: Int = 0
    var memAvailableKB: Int = 0
    var memCachedKB: Int = 0
    var memBuffersKB: Int = 0
    var swapTotalKB: Int = 0
    var swapFreeKB: Int = 0
    var diskTotalKB: Int = 0
    var diskUsedKB: Int = 0
    var diskAvailKB: Int = 0
    var diskPercent: Int = 0
    var diskDevices: [DiskStatus] = []
    var diskReadBytesPerSec: Double = 0
    var diskWriteBytesPerSec: Double = 0
    var diskReadIOPS: Double = 0
    var diskWriteIOPS: Double = 0
    var diskReadWaitMS: Double = 0
    var diskWriteWaitMS: Double = 0
    var diskReadTotalBytes: Double = 0
    var diskWriteTotalBytes: Double = 0
    var network: [NetworkInterfaceStatus] = []
    var networkRetrans: Int = 0
    var networkActiveOpens: Int = 0
    var networkPassiveOpens: Int = 0
    var networkFailedAttempts: Int = 0
    var osName: String = ""
    var services: [ServiceStatus] = []
    var containers: [ContainerStatus] = []
    var checks: [CheckStatus] = []
    var warnings: [WarningItem] = []
    var exitCode: Int32?
    var duration: TimeInterval = 0
    var rawOutput: String = ""
    var stderr: String = ""
    var timedOut: Bool = false

    var memoryUsedKB: Int {
        let available = memAvailableKB > 0 ? memAvailableKB : memFreeKB
        return max(0, memTotalKB - available)
    }

    var memoryUsedPercent: Double {
        guard memTotalKB > 0 else { return 0 }
        return min(1, max(0, Double(memoryUsedKB) / Double(memTotalKB)))
    }

    var pageCacheKB: Int {
        max(0, memCachedKB + memBuffersKB)
    }

    var swapUsedKB: Int {
        max(0, swapTotalKB - swapFreeKB)
    }

    var swapUsedPercent: Double {
        guard swapTotalKB > 0 else { return 0 }
        return min(1, max(0, Double(swapUsedKB) / Double(swapTotalKB)))
    }

    var diskUsedPercent: Double {
        if diskPercent > 0 {
            return min(1, max(0, Double(diskPercent) / 100))
        }
        guard diskTotalKB > 0 else { return 0 }
        return min(1, max(0, Double(diskUsedKB) / Double(diskTotalKB)))
    }

    var uptimeText: String {
        let total = Int(uptimeSeconds)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 {
            return L("%d 天 %d 小时", days, hours)
        }
        if hours > 0 {
            return L("%d 小时 %d 分钟", hours, minutes)
        }
        return L("%d 分钟", minutes)
    }

    var loadText: String {
        String(format: "%.2f / %.2f / %.2f", load1, load5, load15)
    }

    static func formatKB(_ kb: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, kb)) * 1024, countStyle: .file)
    }

    static func formatBytes(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytes)), countStyle: .file)
    }

    static func formatRate(_ bytesPerSecond: Double) -> String {
        formatBytes(bytesPerSecond) + "/s"
    }
}
