import SwiftUI

@main
@MainActor
struct ServerPilotApp: App {
    @State private var store = HostStore()
    @State private var pool = ConnectionPool()

    var body: some Scene {
        WindowGroup {
            HostListView()
                .environment(store)
                .environment(pool)
        }
    }
}
