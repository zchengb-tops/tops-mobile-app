import SwiftUI

private extension Color {
    static let analysisAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.71, green: 0.60, blue: 1, alpha: 1)
            : UIColor(red: 0.44, green: 0.25, blue: 0.86, alpha: 1)
    })
}

struct AnalysisCostMap: View {
    @Environment(AppStore.self) private var store
    let benchmark: AnalysisBenchmark
    let scrollToTop: () -> Void

    @Environment(\.newsPath) private var newsPath
    @State private var budget: Double?
    @State private var selectedID: String?
    @State private var detail: AnalysisModel?

    var body: some View {
        let rows = benchmark.models.filter { $0.fits(budget: budget) }
        let selected = rows.first { $0.id == selectedID } ?? rows.first
        VStack(alignment: .leading, spacing: store.feedDensity.spacing(12)) {
            if benchmark.plot != nil || !benchmark.budgets.isEmpty {
                HStack {
                    if benchmark.plot != nil {
                        Text("智能指数 ↑").channelText(14, weight: .semibold)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("analysis-intelligence-heading")
                    }
                    Spacer()
                    if !benchmark.budgets.isEmpty { budgetMenu }
                }
            }
            if let plot = benchmark.plot {
                AnalysisScatterPlot(plot: plot, budget: budget, selectedID: selected?.id) { selectedID = $0.id }
            }
            if let selected {
                Button { detail = selected } label: {
                    AnalysisSummary(model: selected)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selected.id)
                .accessibilityValue(selected.spokenMetrics)
                .accessibilityHint("查看各项排名")
                .accessibilityIdentifier("analysis-selected")
            }
            AnalysisTable(rows: rows, selectedID: selected?.id) { model in
                selectedID = model.id
                scrollToTop()
            }
        }
        .onChange(of: budget) {
            selectedID = selected?.id
        }
        .onChange(of: benchmark.budgets) { _, limits in
            if let budget, !limits.contains(budget) { self.budget = nil }
        }
        .sheet(item: $detail) { model in
            AnalysisModelDetails(model: model) { url in
                detail = nil
                newsPath?.wrappedValue.append(NewsItem(raw: .object([
                    "title": .string(model.id), "url": .string(url.absoluteString)
                ]), index: 0))
            }
        }
    }

    private var budgetMenu: some View {
        Menu {
            Picker("每次任务成本上限", selection: $budget) {
                Text("不限预算").tag(nil as Double?)
                ForEach(benchmark.budgets, id: \.self) { limit in
                    Text(budgetLabel(limit)).tag(Optional(limit))
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(budgetLabel(budget)).channelText(12, weight: .medium).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
            .frame(minHeight: 44)
        }
        .accessibilityLabel("每次任务成本上限")
        .accessibilityValue(budgetLabel(budget))
        .accessibilityIdentifier("analysis-budget")
    }

    private func budgetLabel(_ value: Double?) -> String {
        value.map { String(format: "每次 ≤ $%.2f", $0) } ?? "不限预算"
    }
}

private extension AnalysisModel {
    var spokenMetrics: String {
        AnalysisMetric.allCases.map { metric in
            let value = readings[metric]?.formatted ?? "暂无数据"
            return "\(metric.title) \(value)"
        }.joined(separator: "，")
    }
}

private struct AnalysisLogo: View {
    let model: AnalysisModel
    var body: some View {
        Group {
            if let asset = model.point.logoAsset {
                Image(asset).resizable().scaledToFit().foregroundStyle(analysisColor(model.point.color))
            } else {
                Text(String(model.id.prefix(1))).font(.system(size: 15, weight: .bold))
                    .foregroundStyle(analysisColor(model.point.color))
            }
        }.accessibilityHidden(true)
    }
}

private struct AnalysisScatterPlot: View {
    let plot: AnalysisPlot
    let budget: Double?
    let selectedID: String?
    let select: (AnalysisModel) -> Void

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { geometry in
                let size = geometry.size
                let positions = plot.positions(in: size)
                let cap = budget.flatMap { price in plot.costTicks.last.map { min(price / $0, 1) } } ?? 1
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [.analysisAccent.opacity(0.07), .clear, .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if cap < 1 {
                        Rectangle().fill(.secondary.opacity(0.1))
                            .frame(width: size.width * (1 - cap)).offset(x: size.width * cap)
                    }
                    axes(in: size)
                    ForEach(positions) { position in
                        if position.displaced {
                            Path { path in
                                path.move(to: position.anchor)
                                path.addLine(to: position.center)
                            }.stroke(Color.secondary.opacity(0.5), lineWidth: 0.8)
                            Circle().fill(.secondary).frame(width: 4, height: 4)
                                .position(position.anchor)
                        }
                    }
                    ForEach(positions) { position in
                        marker(position.model).position(position.center)
                    }
                }
            }
            .frame(height: 268)
            .padding(.leading, 31).padding(.trailing, 14)
            .padding(.top, 4).padding(.bottom, 22)
            Text("每次任务成本（USD）").channelText(11).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analysis-cost-map")
    }

    private func axes(in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            let dash = StrokeStyle(lineWidth: 0.7, dash: [3, 3])
            ForEach(plot.scoreTicks.indices, id: \.self) { index in
                let y = size.height * (1 - CGFloat(index) / CGFloat(plot.scoreTicks.count - 1))
                Path { line in
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                }.stroke(.secondary.opacity(0.25), style: dash)
                Text(plot.scoreTicks[index], format: .number.precision(.fractionLength(0...1)))
                    .fixedSize().position(x: -17, y: y)
            }
            ForEach(plot.costTicks.indices, id: \.self) { index in
                let x = size.width * CGFloat(index) / CGFloat(plot.costTicks.count - 1)
                Path { line in
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                }.stroke(.secondary.opacity(0.25), style: dash)
                Text(plot.costLabel(at: index)).fixedSize().position(x: x, y: size.height + 14)
            }
        }
        .font(.system(size: 10.5)).monospacedDigit()
        .foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private func marker(_ model: AnalysisModel) -> some View {
        let selected = model.id == selectedID
        let available = model.fits(budget: budget)
        return Button { select(model) } label: {
            AnalysisLogo(model: model).frame(width: 19, height: 19)
                .frame(width: 31, height: 31)
                .background(Color(uiColor: .systemBackground), in: Circle())
                .overlay(Circle().stroke(Color.secondary.opacity(0.16), lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                .overlay {
                    if selected {
                        Circle().stroke(Color.analysisAccent, lineWidth: 2).padding(-2)
                            .background(Color.analysisAccent.opacity(0.08), in: Circle().inset(by: -6))
                    }
                }
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(!available).opacity(available ? 1 : 0.25)
        .accessibilityLabel(model.id).accessibilityValue(model.spokenMetrics)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("analysis-marker-\(model.index)")
    }
}

extension AnalysisPlot {
    struct Position: Identifiable {
        let model: AnalysisModel
        let anchor: CGPoint
        let center: CGPoint
        var id: String { model.id }
        var displaced: Bool { hypot(center.x - anchor.x, center.y - anchor.y) > 16 }
    }

    func costLabel(at index: Int) -> String {
        let step = costTicks[1]
        let decimals = step < 0.01 ? 3 : step < 1 ? 2 : step == step.rounded() ? 0 : 1
        return String(format: "%.*f", decimals, costTicks[index])
    }

    // Keep the data anchor at the true value. Move only the logo when marks overlap.
    func positions(in size: CGSize) -> [Position] {
        var placed: [Position] = []
        for mark in marks {
            let anchor = CGPoint(x: mark.x * size.width, y: mark.y * size.height)
            let center = Self.freeCenter(near: anchor, size: size, placed: placed)
            placed.append(Position(model: mark.model, anchor: anchor, center: center))
        }
        return placed
    }

    private static func freeCenter(near anchor: CGPoint, size: CGSize, placed: [Position]) -> CGPoint {
        let origin = CGPoint(x: max(12, min(anchor.x, size.width - 12)),
                             y: max(12, min(anchor.y, size.height - 12)))
        func clear(_ point: CGPoint) -> Bool {
            placed.allSatisfy { hypot(point.x - $0.center.x, point.y - $0.center.y) >= 39 }
        }
        if clear(origin) { return origin }
        for radius in stride(from: 5.0, through: 160, by: 5) {
            for step in 0..<16 {
                let angle = Double(step) * .pi / 8
                let center = CGPoint(x: origin.x + radius * cos(angle), y: origin.y + radius * sin(angle))
                if center.x >= 12, center.x <= size.width - 12,
                   center.y >= 12, center.y <= size.height - 12, clear(center) {
                    return center
                }
            }
        }
        return origin
    }
}

private struct AnalysisSummary: View {
    @Environment(AppStore.self) private var store
    let model: AnalysisModel

    var body: some View {
        VStack(alignment: .leading, spacing: store.feedDensity.spacing(13)) {
            HStack(spacing: 8) {
                AnalysisLogo(model: model).frame(width: 19, height: 19)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(model.point.name).channelText(14, weight: .semibold).layoutPriority(1)
                    if !model.point.variant.isEmpty {
                        Text(model.point.variant).channelText(11).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(AnalysisMetric.allCases, id: \.self) { metric in
                    if metric != .intelligence { Divider() }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.title).channelText(11).foregroundStyle(.secondary)
                        Text(model.readings[metric]?.formatted ?? "—")
                            .channelText(18, weight: .semibold).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    .padding(.leading, metric == .intelligence ? 0 : 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }.fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, store.feedDensity.spacing(14))
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 17))
        .contentShape(Rectangle())
    }
}

private struct AnalysisTable: View {
    @Environment(AppStore.self) private var store
    let rows: [AnalysisModel]
    let selectedID: String?
    let select: (AnalysisModel) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("模型 · \(rows.count)").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(AnalysisMetric.allCases, id: \.self) { metric in
                    Text(metric == .intelligence ? metric.title : metric.unit)
                        .frame(width: columnWidth(metric), alignment: .trailing)
                }
            }
            .channelText(12, weight: .medium).foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: 28)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("analysis-table-heading")
            Divider().opacity(0.6)
            ForEach(rows) { model in
                let selected = model.id == selectedID
                Button { select(model) } label: {
                    HStack(spacing: 8) {
                        AnalysisLogo(model: model).frame(width: 19, height: 19)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.point.name).channelText(13, weight: .medium)
                                .foregroundStyle(selected ? Color.analysisAccent : .primary)
                            if !model.point.variant.isEmpty {
                                Text(model.point.variant.dropFirst().dropLast())
                                    .channelText(11).foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(AnalysisMetric.allCases, id: \.self) { metric in
                            metricCell(model.readings[metric], selected: selected)
                                .frame(width: columnWidth(metric), alignment: .trailing)
                        }
                    }
                    .padding(.vertical, store.feedDensity.spacing(4)).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.id)
                .accessibilityValue(model.spokenMetrics)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("analysis-row-\(model.index)")
            }
        }
    }

    private func columnWidth(_ metric: AnalysisMetric) -> CGFloat { metric == .cost ? 72 : 60 }

    private func metricCell(_ reading: AnalysisModel.Reading?, selected: Bool) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(reading?.formatted ?? "—").channelText(12).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Capsule().fill(Color.secondary.opacity(reading == nil ? 0 : 0.13))
                .overlay(alignment: .leading) {
                    if let reading {
                        Capsule().fill(Color.analysisAccent.opacity(selected ? 0.66 : 0.38))
                            .frame(width: 50 * reading.fraction)
                    }
                }
                .frame(width: 50, height: 3).accessibilityHidden(true)
        }
    }
}

private struct AnalysisModelDetails: View {
    let model: AnalysisModel
    let open: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                AnalysisLogo(model: model).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.point.name).channelText(17, weight: .semibold)
                    if !model.point.variant.isEmpty {
                        Text(model.point.variant).channelText(12).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let url = model.detailsURL {
                    Button { open(url) } label: {
                        Image(systemName: "arrow.up.right").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("打开模型原文")
                    .accessibilityIdentifier("analysis-source")
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .background(.quaternary, in: Circle())
                }
                .accessibilityLabel("关闭")
                .accessibilityIdentifier("analysis-close")
            }.foregroundStyle(.primary)
            ForEach(AnalysisMetric.allCases, id: \.self) { metric in
                VStack(spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(metric.title).channelText(13)
                        if let reading = model.readings[metric] {
                            Text("第 \(reading.rank) 名").channelText(11).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(reading.formatted).channelText(17, weight: .semibold).monospacedDigit()
                            if metric != .intelligence {
                                Text(metric.unit).channelText(11).foregroundStyle(.secondary)
                            }
                        } else {
                            Spacer()
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                    if let reading = model.readings[metric] {
                        Capsule().fill(Color.secondary.opacity(0.13))
                            .overlay(alignment: .leading) {
                                GeometryReader { bounds in
                                    Capsule().fill(analysisColor(model.point.color))
                                        .frame(width: bounds.size.width * reading.fraction)
                                }
                            }.frame(height: 4)
                    }
                }
                .frame(minHeight: 44).accessibilityElement(children: .combine)
            }
        }
        .padding(20)
        .presentationDetents([.height(280), .large])
        .presentationDragIndicator(.visible)
    }
}
