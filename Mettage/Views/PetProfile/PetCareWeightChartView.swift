import SwiftUI

/// Lightweight native SwiftUI weight trend chart (olive green + warm cream editorial style).
/// Zero third-party dependencies; supports 0 records (real empty state), 1 record,
/// all-equal weights, and multi-point smooth curve inspection.
struct PetCareWeightChartView: View {
    let points: [PetWeightChartPoint]
    let latestWeightKg: Double?
    let deltaKg: Double?
    let minWeightKg: Double?
    let maxWeightKg: Double?
    let totalCount: Int
    let isChinese: Bool
    var onAddWeight: (() -> Void)? = nil

    @State private var selectedPointId: String? = nil

    private var activePoint: PetWeightChartPoint? {
        if let selectedPointId,
           let matched = points.first(where: { $0.id == selectedPointId }) {
            return matched
        }
        return points.last
    }

    private var hasAnyData: Bool {
        !points.isEmpty || latestWeightKg != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if !hasAnyData {
                PetWeightChartEmptyCard(
                    isChinese: isChinese,
                    onAddWeight: onAddWeight
                )
            } else {
                PetWeightSummaryHeaderCard(
                    latestWeightKg: latestWeightKg ?? points.last?.weightKg,
                    deltaKg: deltaKg,
                    minWeightKg: minWeightKg ?? points.map(\.weightKg).min(),
                    maxWeightKg: maxWeightKg ?? points.map(\.weightKg).max(),
                    totalCount: max(totalCount, points.count),
                    isChinese: isChinese
                )

                if !points.isEmpty {
                    PetWeightTrendPlotCard(
                        points: points,
                        activePoint: activePoint,
                        isChinese: isChinese,
                        onSelectPoint: { pointId in
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                selectedPointId = pointId
                            }
                        }
                    )
                }
            }
        }
        .onChange(of: points.map(\.id)) { _, newIds in
            if let selectedPointId, !newIds.contains(selectedPointId) {
                self.selectedPointId = nil
            }
        }
    }
}

// MARK: - Empty State Card (Zero Fake Data)

private struct PetWeightChartEmptyCard: View {
    let isChinese: Bool
    let onAddWeight: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 56, height: 56)
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }

            VStack(spacing: 5) {
                Text(isChinese ? "还没有体重成长曲线" : "No Weight Curve Yet")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Text(
                    isChinese
                        ? "记录毛孩子的第一条体重，持续追踪TA的成长变化趋势。"
                        : "Record your pet's first weight to start tracking their real growth curve."
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            }

            if let onAddWeight {
                Button(action: onAddWeight) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(isChinese ? "记录第一条体重" : "Record First Weight")
                            .font(Theme.Typography.label)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.lg)
        .frame(maxWidth: .infinity)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }
}

// MARK: - Top Summary Card

private struct PetWeightSummaryHeaderCard: View {
    let latestWeightKg: Double?
    let deltaKg: Double?
    let minWeightKg: Double?
    let maxWeightKg: Double?
    let totalCount: Int
    let isChinese: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isChinese ? "最新体重" : "Latest Weight")
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkSecondary)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(formattedWeight(latestWeightKg))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkPrimary)

                        Text("kg")
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }

                Spacer(minLength: 8)

                PetWeightDeltaCapsule(
                    deltaKg: deltaKg,
                    totalCount: totalCount,
                    isChinese: isChinese
                )
            }

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)

            HStack(spacing: Theme.Spacing.sm) {
                rangeMetricItem(
                    label: isChinese ? "历史最低" : "Min",
                    value: minWeightKg.map { "\(formattedWeight($0)) kg" } ?? "--"
                )

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 1, height: 26)

                rangeMetricItem(
                    label: isChinese ? "历史最高" : "Max",
                    value: maxWeightKg.map { "\(formattedWeight($0)) kg" } ?? "--"
                )

                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 1, height: 26)

                rangeMetricItem(
                    label: isChinese ? "记录条数" : "Records",
                    value: isChinese ? "\(totalCount) 条" : "\(totalCount)"
                )
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private func rangeMetricItem(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkTertiary)
            Text(value)
                .font(Theme.Typography.label)
                .monospacedDigit()
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func formattedWeight(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.2f", value)
    }
}

private struct PetWeightDeltaCapsule: View {
    let deltaKg: Double?
    let totalCount: Int
    let isChinese: Bool

    var body: some View {
        let style = resolveStyle()
        HStack(spacing: 4) {
            Image(systemName: style.symbol)
                .font(.system(size: 13, weight: .bold))
            Text(style.text)
                .font(Theme.Typography.metaSemibold)
                .monospacedDigit()
        }
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(style.background, in: Capsule())
    }

    private func resolveStyle() -> (symbol: String, text: String, foreground: Color, background: Color) {
        guard totalCount >= 2, let deltaKg else {
            return (
                symbol: "sparkles",
                text: isChinese ? "首条记录" : "First Entry",
                foreground: Theme.action,
                background: Theme.tint
            )
        }
        if abs(deltaKg) < 0.005 {
            return (
                symbol: "equal",
                text: isChinese ? "较上次持平" : "Steady",
                foreground: Theme.inkSecondary,
                background: Theme.surfaceMuted
            )
        }
        if deltaKg > 0 {
            return (
                symbol: "arrow.up.right",
                text: String(format: "+%.2f kg", deltaKg),
                foreground: Theme.action,
                background: Theme.tint
            )
        }
        return (
            symbol: "arrow.down.right",
            text: String(format: "%.2f kg", deltaKg),
            foreground: Theme.accentHeart,
            background: Theme.accentHeart.opacity(0.12)
        )
    }
}

// MARK: - Smooth Line & Area Trend Plot Card

private struct PetWeightTrendPlotCard: View {
    let points: [PetWeightChartPoint]
    let activePoint: PetWeightChartPoint?
    let isChinese: Bool
    let onSelectPoint: (String) -> Void

    private let chartHeight: CGFloat = 186

    private var minVal: Double {
        points.map(\.weightKg).min() ?? 0
    }

    private var maxVal: Double {
        points.map(\.weightKg).max() ?? 0
    }

    private var hasSpread: Bool {
        (maxVal - minVal) > 1e-6
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            plotHeader

            GeometryReader { proxy in
                let layout = PetWeightPlotLayout(
                    size: proxy.size,
                    points: points
                )
                ZStack(alignment: .topLeading) {
                    PetWeightPlotReferenceGrid(
                        layout: layout,
                        hasSpread: hasSpread,
                        minVal: minVal,
                        maxVal: maxVal,
                        firstWeightKg: points.first?.weightKg
                    )

                    PetWeightPlotCurveLayer(layout: layout)

                    PetWeightPlotPointsLayer(
                        points: points,
                        coords: layout.coords,
                        activePointId: activePoint?.id,
                        onSelectPoint: onSelectPoint
                    )

                    if let activePoint,
                       let activeIndex = points.firstIndex(where: { $0.id == activePoint.id }),
                       layout.coords.indices.contains(activeIndex) {
                        PetWeightPlotCalloutBadge(
                            weightKg: activePoint.weightKg,
                            coord: layout.coords[activeIndex],
                            canvasWidth: layout.size.width
                        )
                    }
                }
            }
            .frame(height: chartHeight)

            xAxisDateFooter
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }

    private var plotHeader: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(
                    isChinese
                        ? "近 \(points.count) 次趋势"
                        : "Recent \(points.count) Entries"
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                if let activePoint {
                    HStack(spacing: 6) {
                        Text(String(format: "%.2f kg", activePoint.weightKg))
                            .font(Theme.Typography.metaSemibold)
                            .monospacedDigit()
                            .foregroundStyle(Theme.action)

                        Text("·")
                            .foregroundStyle(Theme.inkTertiary)

                        Text(activePoint.recordedAt.dotYMD())
                            .font(Theme.Typography.meta)
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)

                        if let note = activePoint.note, !note.isEmpty {
                            Text("· \(note)")
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkTertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            if points.count >= 2 {
                Text(isChinese ? "点击圆点查看" : "Tap points")
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
    }

    private var xAxisDateFooter: some View {
        HStack {
            if let first = points.first {
                Text(shortAxisDate(first.recordedAt))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }

            Spacer()

            if points.count >= 3,
               let activePoint,
               activePoint.id != points.first?.id,
               activePoint.id != points.last?.id {
                Text(shortAxisDate(activePoint.recordedAt))
                    .font(Theme.Typography.metaSemibold)
                    .monospacedDigit()
                    .foregroundStyle(Theme.action)
                Spacer()
            }

            if points.count >= 2, let last = points.last {
                Text(shortAxisDate(last.recordedAt))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
    }

    private static let axisDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM.dd"
        return formatter
    }()

    private func shortAxisDate(_ date: Date) -> String {
        Self.axisDateFormatter.string(from: date)
    }
}

// MARK: - Extracted Weight Plot Layers (Fast SwiftUI Type-Checking)

private struct PetWeightPlotLayout {
    let size: CGSize
    let horizontalInset: CGFloat = 18
    let topInset: CGFloat = 40
    let bottomInset: CGFloat = 18
    let usableHeight: CGFloat
    let baselineY: CGFloat
    let coords: [CGPoint]

    init(size: CGSize, points: [PetWeightChartPoint]) {
        self.size = size
        let usableWidth = max(1, size.width - horizontalInset * 2)
        let computedHeight = max(1, size.height - topInset - bottomInset)
        self.usableHeight = computedHeight
        self.baselineY = topInset + computedHeight
        self.coords = Self.computeCoordinates(
            points: points,
            usableWidth: usableWidth,
            usableHeight: computedHeight,
            horizontalInset: horizontalInset,
            topInset: topInset
        )
    }

    private static func computeCoordinates(
        points: [PetWeightChartPoint],
        usableWidth: CGFloat,
        usableHeight: CGFloat,
        horizontalInset: CGFloat,
        topInset: CGFloat
    ) -> [CGPoint] {
        guard !points.isEmpty else { return [] }
        if points.count == 1 {
            let y = topInset + usableHeight * (1.0 - CGFloat(points[0].normalizedY))
            return [CGPoint(x: horizontalInset + usableWidth * 0.5, y: y)]
        }

        let step = usableWidth / CGFloat(points.count - 1)
        return points.enumerated().map { index, point in
            let x = horizontalInset + step * CGFloat(index)
            let clampedNorm = min(1.0, max(0.0, point.normalizedY))
            let y = topInset + usableHeight * (1.0 - CGFloat(clampedNorm))
            return CGPoint(x: x, y: y)
        }
    }
}

private struct PetWeightPlotReferenceGrid: View {
    let layout: PetWeightPlotLayout
    let hasSpread: Bool
    let minVal: Double
    let maxVal: Double
    let firstWeightKg: Double?

    var body: some View {
        let midY = layout.topInset + layout.usableHeight * 0.5
        let bottomY = layout.baselineY

        ZStack(alignment: .topLeading) {
            Path { path in
                for y in [layout.topInset, midY, bottomY] {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: layout.size.width, y: y))
                }
            }
            .stroke(
                Theme.hairline,
                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
            )

            if hasSpread {
                Text(String(format: "%.2f", maxVal))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
                    .position(x: 24, y: layout.topInset - 11)

                Text(String(format: "%.2f", minVal))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
                    .position(x: 24, y: bottomY - 11)
            } else if let firstWeightKg {
                Text(String(format: "%.2f kg", firstWeightKg))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
                    .position(x: 34, y: midY - 12)
            }
        }
    }
}

private struct PetWeightPlotCurveLayer: View {
    let layout: PetWeightPlotLayout

    var body: some View {
        ZStack {
            if layout.coords.count == 1, let only = layout.coords.first {
                Path { path in
                    path.move(to: CGPoint(x: layout.horizontalInset, y: only.y))
                    path.addLine(
                        to: CGPoint(
                            x: max(layout.horizontalInset, layout.size.width - layout.horizontalInset),
                            y: only.y
                        )
                    )
                }
                .stroke(
                    Theme.action.opacity(0.35),
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])
                )
            } else if layout.coords.count >= 2 {
                areaPath(for: layout.coords, baselineY: layout.baselineY)
                    .fill(
                        LinearGradient(
                            colors: [
                                Theme.action.opacity(0.24),
                                Theme.action.opacity(0.06),
                                Theme.action.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                smoothLinePath(for: layout.coords)
                    .stroke(
                        Theme.action,
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                    )
            }
        }
    }

    /// Monotone-friendly cubic Bezier path that stays smooth without overshooting flat segments.
    private func smoothLinePath(for coords: [CGPoint]) -> Path {
        var path = Path()
        guard let first = coords.first else { return path }
        path.move(to: first)

        guard coords.count >= 2 else { return path }
        for index in 1..<coords.count {
            let prev = coords[index - 1]
            let curr = coords[index]
            let midX = (prev.x + curr.x) * 0.5
            let control1 = CGPoint(x: midX, y: prev.y)
            let control2 = CGPoint(x: midX, y: curr.y)
            path.addCurve(to: curr, control1: control1, control2: control2)
        }
        return path
    }

    private func areaPath(for coords: [CGPoint], baselineY: CGFloat) -> Path {
        var path = smoothLinePath(for: coords)
        guard let first = coords.first, let last = coords.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: baselineY))
        path.addLine(to: CGPoint(x: first.x, y: baselineY))
        path.closeSubpath()
        return path
    }
}

private struct PetWeightPlotPointsLayer: View {
    let points: [PetWeightChartPoint]
    let coords: [CGPoint]
    let activePointId: String?
    let onSelectPoint: (String) -> Void

    var body: some View {
        ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
            if coords.indices.contains(index) {
                let coord = coords[index]
                let isSelected = activePointId == point.id
                Button {
                    onSelectPoint(point.id)
                } label: {
                    pointMarker(isSelected: isSelected)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .position(coord)
                .accessibilityLabel(
                    "\(point.recordedAt.dotYMD()), \(String(format: "%.2f", point.weightKg)) kg"
                )
            }
        }
    }

    @ViewBuilder
    private func pointMarker(isSelected: Bool) -> some View {
        ZStack {
            if isSelected {
                Circle()
                    .fill(Theme.action.opacity(0.18))
                    .frame(width: 24, height: 24)
                Circle()
                    .fill(Theme.action)
                    .frame(width: 11, height: 11)
                Circle()
                    .strokeBorder(.white, lineWidth: 2)
                    .frame(width: 11, height: 11)
            } else {
                Circle()
                    .fill(Theme.card)
                    .frame(width: 9, height: 9)
                Circle()
                    .strokeBorder(Theme.action, lineWidth: 2)
                    .frame(width: 9, height: 9)
            }
        }
    }
}

private struct PetWeightPlotCalloutBadge: View {
    let weightKg: Double
    let coord: CGPoint
    let canvasWidth: CGFloat

    var body: some View {
        let clampedX = min(max(coord.x, 48), max(48, canvasWidth - 48))
        let calloutY = max(15, coord.y - 24)

        Text(String(format: "%.2f kg", weightKg))
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Theme.action, in: Capsule())
            .position(x: clampedX, y: calloutY)
            .allowsHitTesting(false)
    }
}
