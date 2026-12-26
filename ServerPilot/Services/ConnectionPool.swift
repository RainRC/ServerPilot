import Foundation
import Observation

@MainActor
@Observable
final class ConnectionPool {
    private var controllers: [UUID: ConnectionController] = [:]

    func controller(for host: Host) -> ConnectionController {
        if let existing = controllers[host.id] {
            existing.updateHost(host)
            return existing
        }
        let controller = ConnectionController(host: host)
        controllers[host.id] = controller
        return controller
    }

    func invalidate(hostID: UUID) {
        guard let controller = controllers.removeValue(forKey: hostID) else { return }
        Task {
            await controller.disconnect()
        }
    }

    func remove(hostID: UUID) {
        invalidate(hostID: hostID)
    }

    func disconnectAll() {
        let all = Array(controllers.values)
        Task {
            for controller in all {
                await controller.disconnect()
            }
        }
    }
}
