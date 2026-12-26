import Foundation

// MARK: - Host

enum AuthMethod: String, Codable, CaseIterable, Identifiable, Hashable {
    case password
    case key

    var id: String { rawValue }

    var title: String {
        switch self {
        case .password: return "密码"
        case .key: return "App 密钥"
        }
    }
}

enum HostProfile: String, Codable, CaseIterable, Identifiable, Hashable {
    case mutsumi
    case generic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mutsumi: return "睦头服务器"
        case .generic: return "通用服务器"
        }
    }

    var subtitle: String {
        switch self {
        case .mutsumi: return "预置 AstrBot / NapCat / WorkBuddy / DSH 面板与常用操作"
        case .generic: return "只提供通用诊断操作"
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
    var profile: HostProfile = .mutsumi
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
        profile: HostProfile = .mutsumi,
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
        self.profile = profile
        self.panels = panels
        self.actions = actions
        self.services = services
        self.checks = checks
        self.note = note
    }

    static func makeEmpty() -> Host {
        var host = Host(name: "", hostname: "", port: 22, username: "root")
        host.applyProfileTemplate()
        return host
    }

    mutating func applyProfileTemplate() {
        switch profile {
        case .mutsumi:
            panels = Panel.mutsumiPanels
            actions = ServerAction.mutsumiActions
            services = ["nginx", "docker", "sshd", "dsh", "mihomo"]
            checks = HealthCheck.mutsumiChecks
        case .generic:
            panels = []
            actions = ServerAction.genericActions
            services = ["nginx", "docker", "sshd"]
            checks = []
        }
    }
}

// MARK: - Panels

struct Panel: Identifiable, Codable, Hashable {
    enum Mode: Codable, Hashable {
        case publicPort(port: Int, path: String)
        case tunnel(remotePort: Int, path: String)
    }

    var id: UUID = UUID()
    var title: String
    var symbol: String
    var mode: Mode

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
        }
    }

    func url(host: Host, localPort: Int?) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        switch mode {
        case .publicPort(let port, let path):
            components.host = host.hostname
            components.port = port
            components.path = path
        case .tunnel(_, let path):
            guard let localPort else { return nil }
            components.host = "127.0.0.1"
            components.port = localPort
            components.path = path
        }
        return components.url
    }

    func subtitle(host: Host) -> String {
        switch mode {
        case .publicPort(let port, _):
            return "http://\(host.hostname):\(port)"
        case .tunnel(let port, _):
            return "SSH 隧道 → 127.0.0.1:\(port)"
        }
    }

    static let mutsumiPanels: [Panel] = [
        Panel(title: "AstrBot 面板", symbol: "bubble.left.and.bubble.right", mode: .tunnel(remotePort: 6185, path: "/")),
        Panel(title: "NapCat 面板", symbol: "qrcode", mode: .tunnel(remotePort: 6099, path: "/")),
        Panel(title: "WorkBuddy 面板", symbol: "wand.and.stars", mode: .tunnel(remotePort: 7863, path: "/panel/")),
        Panel(title: "DSH Web", symbol: "sparkles", mode: .tunnel(remotePort: 8188, path: "/")),
        Panel(title: "文档站", symbol: "book", mode: .publicPort(port: 80, path: "/")),
        Panel(title: "照片墙", symbol: "photo.on.rectangle", mode: .publicPort(port: 80, path: "/gallery/")),
        Panel(title: "班级概览", symbol: "graduationcap", mode: .publicPort(port: 80, path: "/classoverview/"))
    ]
}

// MARK: - Actions

struct ServerAction: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Hashable {
        case normal
        case caution
        case danger

        var title: String {
            switch self {
            case .normal: return "只读"
            case .caution: return "会中断服务"
            case .danger: return "危险操作"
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

    static let mutsumiActions: [ServerAction] = [
        ServerAction(title: "重启 AstrBot", subtitle: "docker restart astrbot", symbol: "arrow.clockwise", command: "docker restart astrbot", kind: .caution, timeout: 60),
        ServerAction(title: "重启 NapCat", subtitle: "docker restart napcat", symbol: "arrow.clockwise", command: "docker restart napcat", kind: .caution, timeout: 60),
        ServerAction(title: "重启照片墙", subtitle: "docker restart gallery", symbol: "arrow.clockwise", command: "docker restart gallery", kind: .caution, timeout: 60),
        ServerAction(title: "重启 DSH", subtitle: "systemctl restart dsh", symbol: "arrow.clockwise", command: "systemctl restart dsh", kind: .caution, timeout: 60),
        ServerAction(title: "重启 nginx", subtitle: "systemctl restart nginx", symbol: "arrow.clockwise", command: "systemctl restart nginx", kind: .caution, timeout: 60),
        ServerAction(title: "重启 mihomo", subtitle: "systemctl restart mihomo", symbol: "arrow.clockwise", command: "systemctl restart mihomo", kind: .caution, timeout: 60),
        ServerAction(title: "更新 WorkBuddy", subtitle: "拉取镜像并重建容器", symbol: "arrow.triangle.2.circlepath", command: "cd /opt/workbuddy2api && docker compose pull && docker compose up -d", kind: .danger, timeout: 300),
        ServerAction(title: "同步文档站", subtitle: "/opt/astrbot-docs/sync.sh", symbol: "doc.on.doc", command: "/opt/astrbot-docs/sync.sh", kind: .caution, timeout: 300),
        ServerAction(title: "发布 GitHub Pages", subtitle: "同步后按指纹推送", symbol: "paperplane", command: "SKIP_SYNC=1 /opt/astrbot-docs/auto-deploy-pages.sh", kind: .caution, timeout: 300),
        ServerAction(title: "重建班级概览", subtitle: "/opt/astrbot-docs/build-class.sh", symbol: "graduationcap", command: "/opt/astrbot-docs/build-class.sh", kind: .caution, timeout: 300),
        ServerAction(title: "检查磁盘", subtitle: "df -h + 照片目录大小", symbol: "internaldrive", command: "df -h; echo; du -sh /opt/photo-data 2>/dev/null", kind: .normal, timeout: 40),
        ServerAction(title: "查看内存", subtitle: "free -m", symbol: "memorychip", command: "free -m", kind: .normal, timeout: 15),
        ServerAction(title: "失败的服务", subtitle: "systemctl --failed", symbol: "exclamationmark.triangle", command: "systemctl --failed --no-pager", kind: .normal, timeout: 20),
        ServerAction(title: "AstrBot 日志", subtitle: "最近 80 行", symbol: "text.alignleft", command: "docker logs --tail 80 astrbot", kind: .normal, timeout: 25),
        ServerAction(title: "mihomo 日志", subtitle: "最近 60 行", symbol: "text.alignleft", command: "journalctl -u mihomo -n 60 --no-pager", kind: .normal, timeout: 25),
        ServerAction(title: "重启服务器", subtitle: "sync && reboot", symbol: "power", command: "sync && reboot", kind: .danger, timeout: 10)
    ]

    static let genericActions: [ServerAction] = [
        ServerAction(title: "系统信息", subtitle: "内核、负载、内存、磁盘", symbol: "info.circle", command: "uname -a; echo; uptime; echo; free -m; echo; df -h /", kind: .normal, timeout: 20),
        ServerAction(title: "Docker 容器", subtitle: "docker ps -a", symbol: "shippingbox", command: "docker ps -a --format 'table {{.Names}}\\t{{.Status}}\\t{{.Image}}'", kind: .normal, timeout: 20),
        ServerAction(title: "失败的服务", subtitle: "systemctl --failed", symbol: "exclamationmark.triangle", command: "systemctl --failed --no-pager", kind: .normal, timeout: 20),
        ServerAction(title: "重启 nginx", subtitle: "systemctl restart nginx", symbol: "arrow.clockwise", command: "systemctl restart nginx", kind: .caution, timeout: 60),
        ServerAction(title: "重启 Docker", subtitle: "systemctl restart docker", symbol: "arrow.clockwise", command: "systemctl restart docker", kind: .danger, timeout: 90),
        ServerAction(title: "重启服务器", subtitle: "sync && reboot", symbol: "power", command: "sync && reboot", kind: .danger, timeout: 10)
    ]
}

// MARK: - Health checks

struct HealthCheck: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var url: String

    static let mutsumiChecks: [HealthCheck] = [
        HealthCheck(name: "AstrBot", url: "http://127.0.0.1:6185/"),
        HealthCheck(name: "NapCat", url: "http://127.0.0.1:6099/"),
        HealthCheck(name: "WorkBuddy", url: "http://127.0.0.1:7863/healthz"),
        HealthCheck(name: "照片墙", url: "http://127.0.0.1:8099/health"),
        HealthCheck(name: "DSH", url: "http://127.0.0.1:8188/"),
        HealthCheck(name: "mihomo", url: "http://127.0.0.1:9090/version")
    ]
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

struct ServerStatus: Equatable, Sendable {
    var capturedAt: Date = Date()
    var hostname: String = ""
    var kernel: String = ""
    var uptimeSeconds: Double = 0
    var load1: Double = 0
    var load5: Double = 0
    var load15: Double = 0
    var memTotalKB: Int = 0
    var memFreeKB: Int = 0
    var memAvailableKB: Int = 0
    var swapTotalKB: Int = 0
    var swapFreeKB: Int = 0
    var diskTotalKB: Int = 0
    var diskUsedKB: Int = 0
    var diskAvailKB: Int = 0
    var diskPercent: Int = 0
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
            return "\(days) 天 \(hours) 小时"
        }
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分钟"
        }
        return "\(minutes) 分钟"
    }

    var loadText: String {
        String(format: "%.2f / %.2f / %.2f", load1, load5, load15)
    }

    static func formatKB(_ kb: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, kb)) * 1024, countStyle: .file)
    }
}
