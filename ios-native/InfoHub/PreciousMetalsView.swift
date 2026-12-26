import SwiftUI

struct PreciousMetalsView: View {
    let feed: MetalsFeed
    let availableHeight: CGFloat
    let errorHeight: CGFloat
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scene
    @State private var showHelp = false
    @State private var cursor: Cursor?

    private struct Cursor: Equatable {
        let city: PreciousMetals.City
        let tick: PreciousMetals.Tick
    }

    private var colors: MetalColors { MetalColors(scheme: scheme) }
    private var activePeriod: MetalPeriod? {
        scene == .active && store.selectedChannel == PreciousMetals.code ? feed.period : nil
    }
    private var description: String {
        if feed.snapshot?.showsPreviousSession == true { return "今日暂无报价，显示最近行情 · 北京时间" }
        return feed.period == .day ? "分时走势 · 北京时间" : "观察国际金价与国内金价走势"
    }

    var body: some View {
        VStack(spacing: 0) {
            if feed.hasLoadedPeriod {
                MetalPageLayout(height: availableHeight) { content }.padding(.horizontal, 18)
            } else if feed.failed {
                ChannelErrorPage(height: errorHeight) { await feed.refresh(using: store.api) }
            } else {
                ChannelLoadingView()
            }
        }
            .monospacedDigit()
            .task(id: activePeriod) {
                guard let activePeriod else { cursor = nil; return }
                if (feed.snapshot == nil && !feed.failed) || activePeriod == .day { await feed.refresh(using: store.api) }
                while activePeriod == .day && !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    await feed.refresh(using: store.api)
                }
            }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: store.feedDensity.spacing(12)) {
            header.fixedSize(horizontal: false, vertical: true)
                .padding(.top, store.feedDensity.spacing(8))
            if let snapshot = feed.snapshot {
                ForEach(snapshot.markets, id: \.city) { market in
                    marketSection(market, snapshot: snapshot)
                }
            } else if feed.failed {
                ChannelRetryButton(notice: "报价加载失败") { await feed.refresh(using: store.api) }
            } else {
                ChannelLoadingView()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            MarketChannelHeader(title: "Gold & Silver", subtitle: description, fetchedAt: feed.snapshot?.fetchedAt,
                                accent: colors.gold, muted: colors.muted) {
                ForEach(PreciousMetals.Metal.allCases, id: \.self) { metal in
                    HStack(spacing: 4) {
                        Capsule().fill(colors.tone(metal)).frame(width: 13, height: 3)
                        Text(metal.name).channelText(12)
                    }.fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("metals-header")
            periodSelector
            if let snapshot = feed.snapshot {
                if feed.failed {
                    ChannelRetryButton(notice: "刷新失败，显示上次报价") { await feed.refresh(using: store.api) }
                }
                ratios(snapshot)
            }
        }
    }

    private var periodSelector: some View {
        HStack(spacing: 0) {
            ForEach(MetalPeriod.allCases, id: \.self) { period in
                let selected = feed.period == period
                Button {
                    cursor = nil
                    feed.period = period
                } label: {
                    Text(period.rawValue).channelText(12, weight: .semibold)
                        .foregroundStyle(selected ? colors.onSelection : colors.muted)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background { if selected { Capsule().fill(colors.selection) } }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("metals-\(period.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .background { Capsule().fill(Color(uiColor: .secondarySystemBackground)).frame(height: 32) }
        .buttonStyle(.plain)
        // Balance the inset inside the ratio row's 44 pt tap target.
        .padding(.top, store.feedDensity == .compact ? 12 : 14)
    }

    private func tick(_ market: PreciousMetals.Market, in snapshot: PreciousMetals) -> PreciousMetals.Tick? {
        let first = snapshot.markets.first { $0.latest != nil }
        if let cursor, cursor.city == first?.city || cursor.city == market.city,
           snapshot.nearestTick(to: snapshot.x(cursor.tick)) == cursor.tick { return cursor.tick }
        return market.latest
    }

    private func ratios(_ snapshot: PreciousMetals) -> some View {
        Button { showHelp.toggle() } label: {
            HStack(spacing: 6) {
                Image("metals-ratio").resizable().frame(width: 15, height: 15)
                Text("金银比")
                Spacer()
                ForEach(snapshot.markets, id: \.city) { market in
                    if market.city == .shanghai { Divider().frame(height: 13).padding(.horizontal, 5) }
                    let ratio = tick(market, in: snapshot).flatMap { market.ratio(at: $0) }
                    Text(market.city.name)
                    Text(ratio.map { String(format: "%.2f", $0) } ?? "—")
                        .channelText(13, weight: .semibold).foregroundStyle(Color.primary)
                }
            }
            .channelText(12).foregroundStyle(colors.muted)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("metals-ratios")
        .padding(.bottom, -9)
        .popover(isPresented: $showHelp) {
            VStack(alignment: .leading, spacing: 6) {
                Text("金银比 = 金价 ÷ 银价").font(.headline)
                Text("按同一市场、同一时点的报价计算。比值为 80 时，1 克黄金与 80 克白银等值。")
                Text(feed.period == .day ? "分时涨跌幅以北京时间当日首笔报价为基准。" :
                    "伦敦采用收盘价，上海采用午盘基准价。涨跌幅以区间内各自的首笔报价为基准。")
                    .foregroundStyle(.secondary)
            }.font(.subheadline).padding(18).frame(idealWidth: 290).presentationCompactAdaptation(.popover)
        }
    }

    private func marketSection(_ market: PreciousMetals.Market, snapshot: PreciousMetals) -> some View {
        let selected = tick(market, in: snapshot)
        let delayed = feed.period == .day && market.city == .shanghai
        return VStack(alignment: .leading, spacing: store.feedDensity.spacing(7)) {
            HStack(spacing: 6) {
                Image("metals-" + market.city.rawValue).resizable().scaledToFit().frame(width: 23, height: 23)
                    .accessibilityHidden(true)
                Text(market.city.name).channelText(16, weight: .semibold)
                    .foregroundStyle(Color.primary).accessibilityAddTraits(.isHeader)
                Text(market.city.unit)
                Spacer(minLength: 0)
                if let selected { Text(selected.display) }
            }
            .channelText(11.5).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(colors.muted)
            if delayed { Text("Au(T+D) · Ag(T+D) 延时").channelText(11).foregroundStyle(colors.muted) }
            if let selected, market.latest != nil {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(market.series, id: \.metal) { series in
                        MetalQuoteColumn(series: series, city: market.city, tick: selected, colors: colors)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                MetalChart(snapshot: snapshot, market: market, period: feed.period, tick: selected,
                           inspecting: selected != market.latest || cursor?.city == market.city, colors: colors) { tick in
                    cursor = tick.map { Cursor(city: market.city, tick: $0) }
                }
                // Share any remaining height. On short screens the feed scrolls past this minimum.
                .frame(minHeight: 132, maxHeight: .infinity)
            } else {
                Text("暂无报价").channelText(13).foregroundStyle(colors.muted).frame(maxWidth: .infinity, minHeight: 104)
            }
        }
    }
}

// Propose the visible height, but report the full stack height to the scroll view on small screens.
private struct MetalPageLayout: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

private struct MetalQuoteColumn: View {
    let series: PreciousMetals.Series
    let city: PreciousMetals.City
    let tick: PreciousMetals.Tick
    let colors: MetalColors

    var body: some View {
        let price = series.prices[tick]
        let amount = price.map { city.currency + series.metal.format($0) } ?? "—"
        let title = city.name + series.metal.name
        let value = Text(amount).channelText(19, weight: .semibold).tracking(-0.5)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(colors.tone(series.metal)).frame(width: 8, height: 8)
                if let source = series.source {
                    NavigationLink(value: NewsItem(raw: .object(["title": .string(title), "link": .string(source.absoluteString)]), index: 0)) {
                        value.padding(.vertical, 11).contentShape(Rectangle())
                    }.padding(.vertical, -11).buttonStyle(.plain).accessibilityLabel(title + " " + amount)
                } else {
                    value.accessibilityLabel(title + " " + amount)
                }
                if let price {
                    MetalChange(percent: series.change(price), colors: colors)
                }
            }.lineLimit(1).minimumScaleFactor(0.62)
            if !series.stats.isEmpty {
                HStack(spacing: 3) {
                    ForEach(Array(["高", "低", "均"].enumerated()), id: \.offset) { index, label in
                        if index > 0 { Spacer(minLength: 0) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(label).foregroundStyle(colors.muted)
                            Text(series.stats[index]).foregroundStyle(Color.primary.opacity(0.85))
                        }.channelText(10.5).lineLimit(1).minimumScaleFactor(0.68)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MetalColors {
    let gold, silver, gain, loss, muted, grid, rule, selection, onSelection: Color
    func tone(_ metal: PreciousMetals.Metal) -> Color { metal == .gold ? gold : silver }

    init(scheme: ColorScheme) {
        func color(_ light: Int, _ dark: Int) -> Color {
            let rgb = scheme == .dark ? dark : light
            return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        gold = color(0xb5770a, 0xefb750)
        silver = color(0x4578af, 0x91b4e2)
        gain = color(0xc43b44, 0xff8989)
        loss = color(0x008164, 0x57ceae)
        muted = color(0x636c7c, 0xb1b6bf)
        grid = color(0xe0e5ed, 0x383c43)
        rule = color(0xc8cfd9, 0x555b65)
        selection = color(0x474747, 0xe6e6e7)
        onSelection = color(0xffffff, 0x202124)
    }
}

private struct MetalChart: View {
    let snapshot: PreciousMetals
    let market: PreciousMetals.Market
    let period: MetalPeriod
    let tick: PreciousMetals.Tick
    let inspecting: Bool
    let colors: MetalColors
    let select: (PreciousMetals.Tick?) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 46)
            let height = geometry.size.height - 22
            let x = snapshot.x(tick) * width
            ZStack(alignment: .topLeading) {
                ForEach(market.axis.ticks, id: \.self) { value in
                    let y = market.axis.y(value) * height
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                    .stroke(value == 0 ? colors.rule : colors.grid,
                            style: StrokeStyle(lineWidth: 0.8, dash: value == 0 ? [] : [3, 3]))
                    let label = value.formatted(.number.precision(.fractionLength(0...2)).sign(strategy: .always(includingZero: false)))
                    Text(label + "%").channelText(10).foregroundStyle(colors.muted)
                        .lineLimit(1).minimumScaleFactor(0.65).frame(width: 42, alignment: .leading)
                        .position(x: width + 26, y: y)
                }
                MetalLines(snapshot: snapshot, market: market, intraday: period == .day, colors: colors)
                    .equatable().frame(width: width, height: height)
                if inspecting {
                    Path { path in
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                    }.stroke(colors.muted, style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                }
                ForEach(market.series, id: \.metal) { line in
                    if let price = line.prices[tick] {
                        Circle().fill(colors.tone(line.metal))
                            .overlay { Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5) }
                            .frame(width: 8, height: 8)
                            .position(x: x, y: market.axis.y(line.change(price)) * height)
                    }
                }
                timeline(width: width, selected: x).offset(y: height + 1)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .overlay {
                MetalInspection { x, isTap in
                    let next = snapshot.nearestTick(to: x / width)
                    select(isTap && inspecting && next == tick ? nil : next)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(market.city.name + "金银涨跌幅")
        .accessibilityIdentifier("metals-chart-" + market.city.rawValue)
        .accessibilityValue(([tick.display] + market.series.map { series in
            series.metal.name + (series.prices[tick].map { market.city.currency + series.metal.format($0) } ?? "暂无报价")
        }).joined(separator: "，"))
        .accessibilityAdjustableAction { direction in
            let current = snapshot.nearestIndex(to: snapshot.x(tick))
            let index = current + (direction == .increment ? 1 : -1)
            if snapshot.timeline.indices.contains(index) { select(snapshot.timeline[index]) }
        }
    }

    private func timeline(width: CGFloat, selected: CGFloat) -> some View {
        let labels = [0.0, 0.33, 0.67, 1.0].map { snapshot.nearestTick(to: $0) }
        let clamp = { (x: CGFloat) in min(max(23, x), width - 23) }
        return ZStack(alignment: .topLeading) {
            ForEach(labels.indices, id: \.self) { index in
                let entry = labels[index]
                let x = snapshot.x(entry) * width
                if labels.firstIndex(of: entry) == index && (!inspecting || abs(clamp(x) - clamp(selected)) > 60) {
                    Text(entry.label(for: period)).foregroundStyle(colors.muted).position(x: clamp(x), y: 10)
                }
            }
            if inspecting {
                Text(tick.label(for: period)).foregroundStyle(colors.onSelection)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(colors.selection, in: RoundedRectangle(cornerRadius: 4))
                    .position(x: clamp(selected), y: 10)
            }
        }.font(.system(size: 10)).frame(width: width, height: 20)
    }
}

// Cursor movements only redraw the markers, never the full price history.
// A pan must reach the channel pager unless the user has already held the chart.
private struct MetalInspection: UIViewRepresentable {
    let inspect: (CGFloat, Bool) -> Void

    func makeUIView(context: Context) -> InspectionView { InspectionView() }

    func updateUIView(_ view: InspectionView, context: Context) {
        view.inspect = inspect
    }

    final class InspectionView: UIView {
        var inspect: ((CGFloat, Bool) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(track))
            hold.minimumPressDuration = 0.25
            addGestureRecognizer(hold)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(track)))
        }

        required init?(coder: NSCoder) { nil }

        @objc private func track(_ gesture: UIGestureRecognizer) {
            let isTap = gesture is UITapGestureRecognizer
            if isTap || gesture.state == .began || gesture.state == .changed {
                inspect?(gesture.location(in: self).x, isTap)
            }
        }
    }
}

private struct MetalLines: View, Equatable {
    let snapshot: PreciousMetals
    let market: PreciousMetals.Market
    let intraday: Bool
    let colors: MetalColors

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.snapshot.id == rhs.snapshot.id && lhs.market.city == rhs.market.city && lhs.colors.gold == rhs.colors.gold
    }

    var body: some View {
        Canvas { context, size in
            for line in market.series {
                var path = Path()
                var segment = [CGPoint]()
                var previous: TimeInterval?
                for quote in line.quotes {
                    if intraday, let previous, quote.tick.seconds - previous > 60 {
                        Self.append(segment, to: &path)
                        segment.removeAll(keepingCapacity: true)
                    }
                    segment.append(CGPoint(x: snapshot.x(quote.tick) * size.width,
                                           y: market.axis.y(line.change(quote.price)) * size.height))
                    previous = quote.tick.seconds
                }
                Self.append(segment, to: &path)
                context.stroke(path, with: .color(colors.tone(line.metal)),
                               style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
            }
        }
    }

    // Weighted harmonic slopes keep the extension's smooth curves within the quoted extrema.
    private static func append(_ points: [CGPoint], to path: inout Path) {
        guard let first = points.first else { return }
        path.move(to: first)
        guard points.count > 1 else { path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)); return }
        func slope(_ i: Int) -> CGFloat {
            (points[i + 1].y - points[i].y) / (points[i + 1].x - points[i].x)
        }
        func tangent(_ i: Int) -> CGFloat {
            if i == 0 { return slope(0) }
            if i == points.count - 1 { return slope(i - 1) }
            let a = slope(i - 1), b = slope(i)
            guard a * b > 0 else { return 0 }
            let left = points[i].x - points[i - 1].x, right = points[i + 1].x - points[i].x
            return 3 * (left + right) / ((2 * right + left) / a + (right + 2 * left) / b)
        }
        for index in 1..<points.count {
            let from = points[index - 1], to = points[index]
            let dx = (to.x - from.x) / 3
            path.addCurve(to: to, control1: CGPoint(x: from.x + dx, y: from.y + dx * tangent(index - 1)),
                          control2: CGPoint(x: to.x - dx, y: to.y - dx * tangent(index)))
        }
    }
}

private struct MetalChange: View {
    let percent: Double
    let colors: MetalColors

    var body: some View {
        let change = (percent * 100).rounded() / 100
        Text(String(format: change > 0 ? "+%.2f%%" : "%.2f%%", change == 0 ? 0 : change))
            .channelText(12, weight: .semibold)
            .foregroundStyle(change > 0 ? colors.gain : change < 0 ? colors.loss : colors.muted)
    }
}

struct MetalQuoteSummary: View {
    let quotes: [PreciousMetals.LatestQuote]
    @Environment(\.colorScheme) private var scheme
    @Environment(AppStore.self) private var store

    var body: some View {
        let colors = MetalColors(scheme: scheme)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())],
                  spacing: store.feedDensity.spacing(16)) {
            ForEach(quotes) { item in
                let quote = VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Circle().fill(colors.tone(item.metal)).frame(width: 7, height: 7)
                        Text(item.title).channelText(13, weight: .medium)
                        Text(item.city == .london ? "/ 盎司" : "/ 克").channelText(11).foregroundStyle(colors.muted)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.city.currency + item.metal.format(item.quote.price)).channelText(17, weight: .semibold)
                        MetalChange(percent: item.change, colors: colors)
                    }
                    Text(item.quote.tick.display + (item.city == .shanghai ? " 延时" : ""))
                        .channelText(11).foregroundStyle(colors.muted)
                }
                .lineLimit(1).minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                if let source = item.source {
                    NavigationLink(value: NewsItem(raw: .object(["title": .string(item.title), "link": .string(source.absoluteString)]), index: 0)) {
                        quote
                    }.buttonStyle(.plain).accessibilityIdentifier("featured-metal-" + item.id)
                } else {
                    quote.accessibilityIdentifier("featured-metal-" + item.id)
                }
            }
        }.monospacedDigit().padding(.vertical, store.feedDensity.spacing(6))
    }
}
