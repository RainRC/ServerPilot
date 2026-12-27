import SwiftUI

struct InfoCard<Content: View>: View {
    let title: String
    let systemImage: String
    private let content: Content

    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 9

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

struct Metric: View {
    let title: String
    let value: String
    var mask: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let mask {
                PrivacyRevealText(
                    text: value,
                    mask: mask,
                    font: .callout.weight(.semibold).monospacedDigit(),
                    lineLimit: 2,
                    minimumScaleFactor: 0.8
                )
            } else {
                Text(value)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UsageBar: View {
    let title: String
    let detail: String
    let fraction: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(detail)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(1, max(0, fraction)))
                .tint(tint)
        }
    }
}

extension ServiceStatus {
    var color: Color {
        if isActive { return .green }
        if isTransitioning { return .orange }
        if state == "inactive" { return .secondary }
        return .red
    }
}

extension CheckStatus.Level {
    var color: Color {
        switch self {
        case .ok: return .green
        case .auth: return .orange
        case .warning: return .orange
        case .down: return .red
        }
    }
}

extension CheckStatus {
    var label: String {
        switch level {
        case .ok: return "\(code)"
        case .auth: return L("%d 需登录", code)
        case .warning: return "\(code)"
        case .down: return code == 0 ? L("无法连接") : "\(code)"
        }
    }
}

extension ServerAction.Kind {
    var color: Color {
        switch self {
        case .normal: return .blue
        case .caution: return .orange
        case .danger: return .red
        }
    }
}
