import SwiftUI

struct CodexRadarContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    fileprivate static let source = NewsItem(raw: .object([
        "title": .string("OpenAI Model Benchmark"),
        "link": .string("https://codex-reset-radar.pages.dev/#stationmaster-round")
    ]), index: 0)

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            heading
            if let radar = store.codexRadar {
                if store.channelErrors[CodexRadar.code] != nil {
                    Text("更新失败，显示上次数据").channelText(12).foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                let families = RadarFamily.assign(to: radar.models)
                effortHeader(radar.efforts)
                ForEach(radar.models) { model in
                    let accent = families[model.id, default: .astra].color(in: colorScheme)
                    modelRow(model, efforts: radar.efforts, accent: accent)
                    if model.id != radar.models.last?.id { Divider() }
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
        }.padding(.horizontal, 16).padding(.top, store.feedDensity.spacing(8))
    }

    private func effortHeader(_ efforts: [String]) -> some View {
        HStack(spacing: 2) {
            ForEach(efforts, id: \.self) { effort in
                let label = switch effort {
                case "medium": "MED"
                case "persistent": "PERSIST"
                default: effort.uppercased()
                }
                Text(label).channelText(10, weight: .semibold)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .fontWidth(effort == "persistent" ? .condensed : .standard)
                    .padding(.horizontal, 2)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .accessibilityLabel(effort.uppercased())
                    .accessibilityIdentifier("radar-heading-\(effort)")
            }
        }
        .foregroundStyle(.primary.opacity(0.65))
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 9))
        .padding(.top, store.feedDensity.spacing(12))
        .padding(.bottom, store.feedDensity.spacing(6))
    }

    private func modelRow(_ model: CodexRadar.Model, efforts: [String], accent: Color) -> some View {
        let scores = Set(model.pointsByEffort.values.map(\.displayedIQ))
        let peak = scores.count > 1 ? scores.max() : nil
        return VStack(alignment: .leading, spacing: store.feedDensity.spacing(4)) {
            HStack(spacing: 7) {
                Capsule().fill(accent).frame(width: 3, height: 15).accessibilityHidden(true)
                Text(model.title).channelText(15, weight: .semibold)
            }.accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 2) {
                ForEach(efforts, id: \.self) { effort in
                    let point = model.pointsByEffort[effort]
                    let isPeak = peak != nil && point?.displayedIQ == peak
                    RadarCell(modelTitle: model.title, effort: effort, point: point, accent: accent)
                        .padding(.vertical, 5)
                        .background(isPeak ? accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 8))
                        .accessibilityIdentifier("radar-\(model.id)-\(effort)")
                }
            }
        }
        .padding(.top, store.feedDensity.spacing(10))
        .padding(.bottom, store.feedDensity.spacing(7))
    }

    private var heading: some View {
        NavigationLink(value: Self.source) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.source.title).channelText(20, weight: .semibold)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityAddTraits(.isHeader)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { subtitle }
                        VStack(alignment: .leading, spacing: 2) { subtitle }
                    }
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image("channel-codexRadar").resizable().scaledToFit()
                    .frame(width: 36, height: 36)
                    .clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.bottom, 3).accessibilityIdentifier("radar-source")
    }

    @ViewBuilder private var subtitle: some View {
        Text("综合 IQ · 每题平均费用与耗时").channelText(12)
        if let date = store.codexRadar?.updatedAt {
            let dateStyle = Date.FormatStyle.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()
                .locale(Locale(identifier: "zh_CN"))
            Text("\(date.formatted(dateStyle)) 更新").channelText(11)
        }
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

private extension CodexRadar.Point {
    var displayedIQ: Double { score.rounded(.toNearestOrEven) }
}

private struct RadarCell: View {
    let modelTitle: String
    let effort: String
    let point: CodexRadar.Point?
    let accent: Color

    private func price(compact: Bool) -> String {
        guard let amount = point?.averagePriceUsd else { return "—" }
        if compact, amount > 0, amount < 0.01 { return "<$0.01" }
        if amount > 0, amount < 0.000001 { return "<$0.000001" }
        let digits: ClosedRange<Int> = amount > 0 && amount < 0.01 ? 2...6 : 2...2
        let prefix = point?.isPriceEstimated == true ? "≈$" : "$"
        return prefix + amount.formatted(.number.precision(.fractionLength(digits)))
    }
    private func duration(unit: String) -> String {
        guard let minutes = point?.averageMinutes else { return "—" }
        return minutes.formatted(.number.precision(.fractionLength(1))) + "\u{202F}" + unit
    }

    var body: some View {
        let score = point?.displayedIQ.formatted() ?? "—"
        VStack(spacing: 3) {
            Text(score).channelText(18, weight: .semibold)
                .foregroundStyle(point == nil ? .secondary : accent)
                .padding(.horizontal, 3)
            VStack(spacing: 2) {
                Text(price(compact: true))
                Text(duration(unit: "min"))
            }.channelText(11).fontWidth(.condensed).foregroundStyle(.primary.opacity(0.62))
                .padding(.horizontal, 2)
                .opacity(point == nil ? 0 : 1)
        }.monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(minWidth: 0, maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(modelTitle) \(effort.uppercased())")
            .accessibilityValue(point == nil ? "暂无数据" : "综合 IQ \(score)，每题平均费用 \(price(compact: false))，每题平均耗时 \(duration(unit: "分钟"))")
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
