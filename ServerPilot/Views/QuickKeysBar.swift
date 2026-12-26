import SwiftUI

struct QuickKeysBar: View {
    let session: SSHTerminalSession

    private let keys: [(label: String, bytes: [UInt8])] = [
        ("Ctrl+C", [0x03]),
        ("Ctrl+D", [0x04]),
        ("Tab", [0x09]),
        ("Esc", [0x1B]),
        ("↑", [0x1B, 0x5B, 0x41]),
        ("↓", [0x1B, 0x5B, 0x42]),
        ("←", [0x1B, 0x5B, 0x44]),
        ("→", [0x1B, 0x5B, 0x43])
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(keys.indices, id: \.self) { index in
                    Button(keys[index].label) {
                        session.write(keys[index].bytes)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .font(.caption.monospaced())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }
}
