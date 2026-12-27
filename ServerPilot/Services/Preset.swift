import Foundation

struct PresetDocument: Decodable {
    var version: Int
    var hosts: [PresetHost]

    private enum CodingKeys: String, CodingKey {
        case version
        case hosts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        hosts = try container.decode([PresetHost].self, forKey: .hosts)
    }
}

struct PresetHost: Decodable {
    var name: String
    var hostname: String
    var port: Int
    var username: String
    var services: [String]
    var checks: [PresetCheck]
    var panels: [PresetPanel]
    var actions: [PresetAction]

    private enum CodingKeys: String, CodingKey {
        case name
        case hostname
        case port
        case username
        case services
        case checks
        case panels
        case actions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        hostname = try container.decode(String.self, forKey: .hostname)
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 22
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? "root"
        services = try container.decodeIfPresent([String].self, forKey: .services) ?? []
        checks = try container.decodeIfPresent([PresetCheck].self, forKey: .checks) ?? []
        panels = try container.decodeIfPresent([PresetPanel].self, forKey: .panels) ?? []
        actions = try container.decodeIfPresent([PresetAction].self, forKey: .actions) ?? []
    }
}

struct PresetCheck: Decodable {
    var name: String
    var url: String
}

struct PresetPanel: Decodable {
    var title: String
    var symbol: String
    var mode: String
    var port: Int
    var path: String
    var url: String
    var tokenCommand: String

    private enum CodingKeys: String, CodingKey {
        case title
        case symbol
        case mode
        case port
        case path
        case url
        case tokenCommand
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        symbol = try container.decodeIfPresent(String.self, forKey: .symbol) ?? "rectangle.on.rectangle"
        mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "public"
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 80
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? "/"
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        tokenCommand = try container.decodeIfPresent(String.self, forKey: .tokenCommand) ?? ""
    }
}

struct PresetAction: Decodable {
    var title: String
    var subtitle: String
    var symbol: String
    var command: String
    var kind: String
    var timeout: TimeInterval

    private enum CodingKeys: String, CodingKey {
        case title
        case subtitle
        case symbol
        case command
        case kind
        case timeout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        command = try container.decode(String.self, forKey: .command)
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        symbol = try container.decodeIfPresent(String.self, forKey: .symbol) ?? "terminal"
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "caution"
        timeout = try container.decodeIfPresent(TimeInterval.self, forKey: .timeout) ?? 60
    }
}

enum PresetError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidHost(String)
    case notHTTPS
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return L("不支持的预设版本：%d。当前支持版本 1。", version)
        case .invalidHost(let name):
            return L("预设中的服务器信息无效：%@。", name)
        case .notHTTPS:
            return L("预设 URL 必须使用 HTTPS。")
        case .httpStatus(let status):
            return L("下载预设失败，HTTP 状态码：%d。", status)
        }
    }
}

enum PresetImporter {
    static func decode(_ data: Data) throws -> [Host] {
        let document = try JSONDecoder().decode(PresetDocument.self, from: data)
        guard document.version == 1 else {
            throw PresetError.unsupportedVersion(document.version)
        }

        return try document.hosts.map { preset in
            let name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let hostname = preset.hostname.trimmingCharacters(in: .whitespacesAndNewlines)
            let username = preset.username.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !hostname.isEmpty, !username.isEmpty,
                  (1...65535).contains(preset.port) else {
                throw PresetError.invalidHost(preset.name)
            }

            var host = Host(
                name: name,
                hostname: hostname,
                port: preset.port,
                username: username
            )
            host.services = preset.services
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            host.checks = preset.checks.map {
                HealthCheck(name: $0.name, url: $0.url)
            }
            host.panels = preset.panels.map { panel in
                let port = min(65535, max(1, panel.port))
                let path = normalizedPath(panel.path)
                let symbol = panel.symbol.isEmpty ? "rectangle.on.rectangle" : panel.symbol
                let mode: Panel.Mode
                switch panel.mode.lowercased() {
                case "tunnel":
                    mode = .tunnel(remotePort: port, path: path)
                case "url":
                    if panel.url.isEmpty {
                        mode = .publicPort(port: port, path: path)
                    } else {
                        mode = .customURL(panel.url)
                    }
                default:
                    mode = .publicPort(port: port, path: path)
                }
                var newPanel = Panel(title: panel.title, symbol: symbol, mode: mode)
                let command = panel.tokenCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                newPanel.tokenCommand = command.isEmpty ? nil : command
                return newPanel
            }
            host.actions = preset.actions.map { action in
                let kind: ServerAction.Kind
                switch action.kind.lowercased() {
                case "normal":
                    kind = .normal
                case "danger":
                    kind = .danger
                default:
                    kind = .caution
                }
                return ServerAction(
                    title: action.title,
                    subtitle: action.subtitle,
                    symbol: action.symbol.isEmpty ? "terminal" : action.symbol,
                    command: action.command,
                    kind: kind,
                    timeout: action.timeout > 0 ? action.timeout : 60
                )
            }
            return host
        }
    }

    static func normalizedPath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "/" }
        return trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
    }
}
