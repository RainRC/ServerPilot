import SwiftUI

struct DashboardSample: Identifiable {
    let id = UUID()
    let date: Date
    let cpu: Double
    let memory: Double
    let diskRead: Double
    let diskWrite: Double
    let netRx: Double
    let netTx: Double
}

struct DashboardCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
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

struct RingGauge<Content: View>: View {
    let fraction: Double
    let color: Color
    var lineWidth: CGFloat = 8
    private let content: Content

    init(
        fraction: Double,
        color: Color,
        lineWidth: CGFloat = 8,
        @ViewBuilder content: () -> Content
    ) {
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.content = content()
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            content
        }
        .animation(.easeInOut(duration: 0.8), value: fraction)
    }
}

struct DualRingGauge<Content: View>: View {
    let firstFraction: Double
    let secondFraction: Double
    let firstColor: Color
    let secondColor: Color
    var lineWidth: CGFloat = 8
    private let content: Content

    init(
        firstFraction: Double,
        secondFraction: Double,
        firstColor: Color,
        secondColor: Color,
        lineWidth: CGFloat = 8,
        @ViewBuilder content: () -> Content
    ) {
        self.firstFraction = firstFraction
        self.secondFraction = secondFraction
        self.firstColor = firstColor
        self.secondColor = secondColor
        self.lineWidth = lineWidth
        self.content = content()
    }

    var body: some View {
        let total = max(0, firstFraction) + max(0, secondFraction)
        let first = total > 0 ? max(0, firstFraction) / total : 0
        let second = total > 0 ? max(0, secondFraction) / total : 0
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: first)
                .stroke(firstColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            Circle()
                .trim(from: first, to: first + second)
                .stroke(secondColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            content
        }
        .animation(.easeInOut(duration: 0.8), value: firstFraction)
        .animation(.easeInOut(duration: 0.8), value: secondFraction)
    }
}

struct RingMetric: View {
    let title: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            RingGauge(fraction: fraction, color: color) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.5), value: value)
            }
            .frame(width: 66, height: 66)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct DualRingMetric: View {
    let firstText: String
    let secondText: String
    let firstValue: Double
    let secondValue: Double
    let firstColor: Color
    let secondColor: Color
    let firstLabel: String
    let secondLabel: String

    var body: some View {
        VStack(spacing: 6) {
            DualRingGauge(
                firstFraction: firstValue,
                secondFraction: secondValue,
                firstColor: firstColor,
                secondColor: secondColor
            ) {
                EmptyView()
            }
            .frame(width: 66, height: 66)
            VStack(spacing: 2) {
                HStack(spacing: 3) {
                    Circle().fill(firstColor).frame(width: 4, height: 4)
                    Text(firstLabel)
                    Text(firstText)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.5), value: firstText)
                }
                HStack(spacing: 3) {
                    Circle().fill(secondColor).frame(width: 4, height: 4)
                    Text(secondLabel)
                    Text(secondText)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.5), value: secondText)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

struct HistoryBars: View {
    let values: [Double]
    var slots: Int = 60
    var color: Color = .green
    var label: String = "5 MIN"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let count = max(1, slots)
                let spacing: CGFloat = 1
                let barWidth = max(1, (geo.size.width - CGFloat(count - 1) * spacing) / CGFloat(count))
                let recent = Array(values.suffix(count))
                let offset = count - recent.count
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(0..<count, id: \.self) { index in
                        let value = index < offset ? 0 : recent[index - offset]
                        RoundedRectangle(cornerRadius: 1)
                            .fill(barColor(value))
                            .frame(width: barWidth, height: max(2, geo.size.height * CGFloat(min(1, max(0, value)))))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .animation(.easeInOut(duration: 0.5), value: values)
            }
            .frame(height: 28)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func barColor(_ value: Double) -> Color {
        if value > 0.8 { return .red }
        if value > 0.5 { return .orange }
        return color
    }
}

struct VerticalBar: View {
    let fraction: Double
    let color: Color
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color.opacity(0.18))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(color)
                        .frame(height: max(2, geo.size.height * CGFloat(min(1, max(0, fraction)))))
                }
                .animation(.easeInOut(duration: 0.6), value: fraction)
            }
            .frame(width: 32, height: 46)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

struct RateMetric: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.5), value: value)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CPUStat: View {
    let label: String
    let value: Double
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text("\(Int(value.rounded()))%")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.5), value: value)
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 4, height: 4)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct LoadBar: View {
    let value: Double
    let maxValue: Double
    let color: Color
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color.opacity(0.18))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(height: max(2, geo.size.height * CGFloat(min(1, max(0, value / max(1, maxValue))))))
                }
                .animation(.easeInOut(duration: 0.6), value: value)
            }
            .frame(width: 24, height: 46)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct MemoryStat: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.5), value: value)
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 4, height: 4)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NetworkStat: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.5), value: value)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct DiskRow: View {
    let disk: DiskStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(disk.device)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(disk.mountPoint)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            HStack {
                Text(disk.filesystem)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(ServerStatus.formatKB(disk.usedKB)) / \(ServerStatus.formatKB(disk.sizeKB))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            DiskBar(fraction: disk.usedPercent, color: diskColor(disk.usedPercent))
        }
    }

    private func diskColor(_ value: Double) -> Color {
        if value > 0.8 { return .red }
        if value > 0.6 { return .orange }
        return .green
    }
}

struct DiskBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color.opacity(0.18))
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: max(0, geo.size.width * CGFloat(min(1, max(0, fraction)))))
            }
            .animation(.easeInOut(duration: 0.6), value: fraction)
        }
        .frame(height: 10)
    }
}

struct DiskIOStat: View {
    let readSpeed: String
    let writeSpeed: String
    let readBytes: String
    let writeBytes: String
    let readIOPS: String
    let writeIOPS: String
    let readWait: String
    let writeWait: String

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("")
                    .frame(width: 28, alignment: .leading)
                Text("SPEED").frame(maxWidth: .infinity)
                Text("BYTES").frame(maxWidth: .infinity)
                Text("IOPS").frame(maxWidth: .infinity)
                Text("WAIT").frame(maxWidth: .infinity)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)

            row(label: "RD", speed: readSpeed, bytes: readBytes, iops: readIOPS, wait: readWait)
            row(label: "WD", speed: writeSpeed, bytes: writeBytes, iops: writeIOPS, wait: writeWait)
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func row(label: String, speed: String, bytes: String, iops: String, wait: String) -> some View {
        HStack {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .leading)
            Text(speed).frame(maxWidth: .infinity)
            Text(bytes).frame(maxWidth: .infinity)
            Text(iops).frame(maxWidth: .infinity)
            Text(wait).frame(maxWidth: .infinity)
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}
