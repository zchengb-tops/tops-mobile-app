import SwiftUI

struct CodexRadarContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption2) private var effortColumnWidth = 60.0

    fileprivate static let source = NewsItem(raw: .object([
        "title": .string("OpenAI Model Benchmark"),
        "link": .string("https://codex-reset-radar.pages.dev/#stationmaster-round")
    ]), index: 0)

    var body: some View {
        LazyVStack(alignment: .leading, spacing: store.feedDensity.spacing(9)) {
            heading
            if let radar = store.codexRadar {
                if store.channelErrors[CodexRadar.code] != nil {
                    Text("更新失败，显示上次数据").channelText(12).foregroundStyle(.secondary)
                }
                let families = RadarFamily.assign(to: radar.models)
                ForEach(radar.models) { model in
                    let accent = families[model.id, default: .astra].color(in: colorScheme)
                    modelRow(model, efforts: radar.efforts, accent: accent)
                    if model.id != radar.models.last?.id {
                        Divider()
                    }
                }
            } else if store.loading {
                ProgressView("正在同步榜单…").frame(maxWidth: .infinity, minHeight: 180)
            } else {
                ContentUnavailableView {
                    Label("Codex Radar 榜单暂时不可用", systemImage: "chart.bar")
                } actions: {
                    Button("重新加载") { Task { await store.refresh() } }
                }
            }
        }.padding(.horizontal, 16).padding(.top, store.feedDensity.spacing(12))
    }

    private func modelRow(_ model: CodexRadar.Model, efforts: [String], accent: Color) -> some View {
        let columnWidth = effortColumnWidth * store.readingScale
        let columns = [GridItem(.adaptive(minimum: columnWidth), spacing: 4)]
        return VStack(alignment: .leading, spacing: store.feedDensity.spacing(5)) {
            HStack(spacing: 7) {
                Capsule().fill(accent).frame(width: 3, height: 15).accessibilityHidden(true)
                Text(model.title).channelText(15, weight: .semibold)
            }.accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: store.feedDensity.spacing(5)) {
                ForEach(efforts, id: \.self) { effort in
                    RadarCell(modelTitle: model.title, effort: effort, point: model.pointsByEffort[effort], accent: accent)
                        .accessibilityIdentifier("radar-\(model.id)-\(effort)")
                }
            }
        }
    }

    private var heading: some View {
        NavigationLink(value: Self.source) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.source.title).channelText(20, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    Text("综合 IQ · 每题平均费用与耗时").channelText(12).foregroundStyle(.secondary)
                    if let date = store.codexRadar?.updatedAt {
                        let dateStyle = Date.FormatStyle.dateTime.month().day().hour().minute()
                            .locale(Locale(identifier: "zh_CN"))
                        Text("更新于 \(date.formatted(dateStyle))")
                            .channelText(11).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image("channel-codexRadar").resizable().scaledToFit()
                    .frame(width: 40, height: 40)
                    .clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.bottom, 3).accessibilityIdentifier("radar-source")
    }
}

struct CodexRadarSummary: View {
    let radar: CodexRadar

    var body: some View {
        ForEach(radar.highlights.prefix(6)) { highlight in
            NavigationLink(value: CodexRadarContent.source) {
                HStack(spacing: 8) {
                    Text(highlight.model.title).channelText(14, weight: .medium)
                    Spacer(minLength: 4)
                    Text(highlight.effort.uppercased()).channelText(11).foregroundStyle(.secondary)
                    Text("\(highlight.point.score.formatted()) IQ").channelText(14, weight: .semibold)
                        .monospacedDigit()
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 20)
        }
    }
}

private struct RadarCell: View {
    let modelTitle: String
    let effort: String
    let point: CodexRadar.Point?
    let accent: Color

    private var effortLabel: String { effort == "medium" ? "MED" : effort.uppercased() }
    private var price: String {
        guard let amount = point?.averagePriceUsd else { return "—" }
        if amount > 0, amount < 0.000001 { return "<$0.000001" }
        let digits: ClosedRange<Int> = amount > 0 && amount < 0.01 ? 2...6 : 2...2
        let prefix = point?.isPriceEstimated == true ? "≈$" : "$"
        return prefix + amount.formatted(.number.precision(.fractionLength(digits)))
    }
    private var duration: String {
        guard let minutes = point?.averageMinutes else { return "—" }
        return minutes.formatted(.number.precision(.fractionLength(1))) + " 分钟"
    }

    var body: some View {
        let score = point.map { $0.score.formatted(.number.precision(.fractionLength(0))) } ?? "—"
        VStack(spacing: 1) {
            Text(effortLabel).channelText(10, weight: .semibold).foregroundStyle(.secondary)
            Text(score).channelText(18, weight: .semibold).monospacedDigit()
                .foregroundStyle(point == nil ? .secondary : accent)
            VStack(spacing: 0) {
                Text(price)
                Text(duration)
            }.channelText(11).monospacedDigit().foregroundStyle(.secondary)
                .opacity(point == nil ? 0 : 1)
        }.multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(modelTitle) \(effortLabel)")
            .accessibilityValue(point == nil ? "暂无数据" : "综合 IQ \(score)，每题平均费用 \(price)，每题平均耗时 \(duration)")
    }
}

private enum RadarFamily: String {
    case astra, sol, terra, luna, coral, gold, sage, sky, slate
    case gpt55 = "5.5"

    static func assign(to models: [CodexRadar.Model]) -> [String: Self] {
        let named: [Self] = [.astra, .sol, .terra, .luna, .gpt55]
        let fallback: [Self] = [.astra, .coral, .gold, .sage, .sky, .slate]
        var nextFallback = 0
        return Dictionary(uniqueKeysWithValues: models.map { model in
            if let family = named.first(where: { model.id.contains($0.rawValue) }) {
                return (model.id, family)
            }
            defer { nextFallback += 1 }
            return (model.id, fallback[nextFallback % fallback.count])
        })
    }

    // Match the light and dark row accents in the extension's CodexRadar.vue.
    func color(in scheme: ColorScheme) -> Color {
        let colors: (light: String, dark: String)
        switch self {
        case .astra: colors = ("#a74760", "#dc7887")
        case .sol: colors = ("#895a13", "#e6c284")
        case .terra: colors = ("#286d77", "#74b9c2")
        case .luna: colors = ("#503f64", "#b1a7be")
        case .gpt55: colors = ("#557e60", "#b5cfbc")
        case .coral: colors = ("#a34a51", "#ef9aa7")
        case .gold: colors = ("#835f21", "#d6aa61")
        case .sage: colors = ("#4e7258", "#8fb79a")
        case .sky: colors = ("#356f7e", "#82c1ca")
        case .slate: colors = ("#756b88", "#aaa0ba")
        }
        return analysisColor(scheme == .dark ? colors.dark : colors.light)
    }
}
