import SwiftUI

/// A non-interactive masked value. The parent controls `revealed`.
struct PrivacyText: View {
    let text: String
    let revealed: Bool
    var mask: String = "******"
    var font: Font = .body
    var lineLimit: Int? = nil

    var body: some View {
        Text(text.isEmpty ? "—" : (revealed ? text : mask))
            .font(font)
            .lineLimit(lineLimit)
    }
}

/// Tap-to-reveal masked value. Resets to hidden whenever it appears.
struct PrivacyRevealText: View {
    let text: String
    var mask: String = "******"
    var font: Font = .body
    var lineLimit: Int? = nil
    var minimumScaleFactor: CGFloat = 1

    @State private var revealed = false

    var body: some View {
        Text(text.isEmpty ? "—" : (revealed ? text : mask))
            .font(font)
            .lineLimit(lineLimit)
            .minimumScaleFactor(minimumScaleFactor)
            .contentShape(Rectangle())
            .onTapGesture {
                revealed.toggle()
            }
            .onAppear {
                revealed = false
            }
            .accessibilityLabel(revealed ? text : "已隐藏")
            .accessibilityHint("轻点以显示或隐藏")
            .accessibilityAddTraits(.isButton)
    }
}
