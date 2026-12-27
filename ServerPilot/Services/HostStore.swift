import Foundation
import Observation

@MainActor
@Observable
final class HostStore {
    var hosts: [Host] = []
    private(set) var lastError: String?

    private let fileURL: URL

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let directory = base.appendingPathComponent("ServerPilot", isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        self.fileURL = directory.appendingPathComponent("hosts.json")
        load()
    }

    func host(id: UUID) -> Host? {
        hosts.first { $0.id == id }
    }

    func add(_ host: Host) {
        hosts.append(host)
        save()
    }

    func update(_ host: Host) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index] = host
        save()
    }

    func delete(_ host: Host) {
        hosts.removeAll { $0.id == host.id }
        KeychainStore.delete(account: KeychainStore.passwordAccount(for: host.id))
        KeychainStore.delete(account: KeychainStore.hostKeyAccount(for: host.id))
        save()
    }

    /// Merges imported hosts by name + hostname. Existing hosts keep their id,
    /// auth method and note so Keychain credentials and host-key pins survive.
    @discardableResult
    func mergePresetHosts(_ imported: [Host]) -> Int {
        var count = 0
        for newHost in imported {
            if let index = hosts.firstIndex(where: {
                $0.name == newHost.name && $0.hostname == newHost.hostname
            }) {
                var merged = hosts[index]
                merged.port = newHost.port
                merged.username = newHost.username
                merged.services = newHost.services
                merged.checks = newHost.checks
                merged.panels = newHost.panels
                merged.actions = newHost.actions
                hosts[index] = merged
            } else {
                hosts.append(newHost)
            }
            count += 1
        }
        save()
        return count
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            hosts = try JSONDecoder().decode([Host].self, from: data)
        } catch {
            lastError = L("读取服务器列表失败：%@", error.localizedDescription)
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(hosts)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            lastError = nil
        } catch {
            lastError = L("保存服务器列表失败：%@", error.localizedDescription)
        }
    }
}
