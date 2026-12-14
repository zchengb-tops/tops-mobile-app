import SwiftUI

struct PolymarketContent: View {
    let feed: PolymarketFeed
    let width: CGFloat
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    private static let source = NewsItem(raw: .object([
        "title": .string("Prediction Markets"), "link": .string(Polymarket.home)
    ]), index: 0)

    private var active: Bool { store.selectedChannel == Polymarket.code }
    private var density: FeedDensity { store.feedDensity }

    var body: some View {
        let colors = MarketColors(scheme: scheme)
        LazyVStack(alignment: .leading, spacing: 0) {
            header(colors)
            if feed.failure == .refresh {
                retry
            } else if !feed.loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 180)
            } else if feed.events.isEmpty && feed.nextCursor == nil {
                Text(feed.category == .all ? "暂无开放的预测事件" : "当前分类暂无热门事件")
                    .channelText(14).foregroundStyle(colors.muted)
                    .frame(maxWidth: .infinity, minHeight: 180)
            }
            ForEach(feed.events) { event in
                MarketRow(event: event, colors: colors, width: width)
                    .overlay(alignment: .top) {
                        if event.id != feed.events.first?.id {
                            Rectangle().fill(colors.divider).frame(height: 0.5)
                        }
                    }
            }
            if feed.nextCursor != nil && feed.failure != .refresh {
                more
            }
        }
        .padding(.horizontal, width < 375 ? 14 : 18)
        .task(id: active ? feed.category : nil) {
            if active && !feed.loaded && feed.failure == nil { await feed.refresh() }
        }
    }

    private func header(_ colors: MarketColors) -> some View {
        VStack(alignment: .leading, spacing: density.spacing(12)) {
            NavigationLink(value: Self.source) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Capsule().fill(colors.blue).frame(width: 3, height: 19 * store.readingScale)
                        Text(Self.source.title).channelText(21, family: "Georgia-Bold")
                            .lineLimit(1).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        if let date = feed.fetchedAt {
                            Text("同步于 \(Self.syncTime.string(from: date))")
                                .channelText(11).foregroundStyle(colors.muted).fixedSize()
                        }
                    }
                    Text("查看热门事件的隐含概率与 24 小时成交量")
                        .channelText(11.5).foregroundStyle(colors.muted).padding(.leading, 11)
                }
                .foregroundStyle(colors.ink)
                .background(alignment: .trailing) {
                    Image("channel-polymarket").resizable().scaledToFit().frame(width: 42, height: 42)
                        .opacity(0.075).accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("polymarket-home")
            MarketCategoryLayout {
                ForEach(Polymarket.Category.allCases, id: \.self) { category in
                    let selected = feed.category == category
                    Button { feed.select(category) } label: {
                        Text(category.title)
                            .channelText(12, weight: selected ? .semibold : .medium)
                            .foregroundStyle(selected ? Color(uiColor: .systemBackground) : colors.ink)
                            .padding(.horizontal, 9)
                            .frame(minWidth: 42, minHeight: density == .compact ? 26 : 29)
                            .background(selected ? colors.blue : Color(uiColor: .secondarySystemBackground), in: Capsule())
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("polymarket-\(category.rawValue)")
                }
            }
        }
        .padding(.top, density.spacing(12))
        .padding(.bottom, density.spacing(6))
    }

    private static let syncTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var retry: some View {
        Button {
            Task { await feed.refresh() }
        } label: {
            Label(feed.events.isEmpty ? "预测事件暂时不可用，点击重试" : "更新失败，显示上次数据，点击重试",
                  systemImage: "arrow.clockwise")
                .channelText(13).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.plain)
    }

    private var more: some View {
        Button {
            Task { await feed.loadMore() }
        } label: {
            Group {
                if feed.loading {
                    ProgressView()
                } else {
                    Label(feed.failure == .more ? "加载失败，点击重试" : "加载更多",
                          systemImage: feed.failure == .more ? "arrow.clockwise" : "chevron.down")
                        .channelText(13, weight: .medium)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(feed.loading)
        .accessibilityIdentifier("polymarket-more")
        .task(id: active ? feed.automaticCursor : nil) {
            if active && feed.automaticCursor != nil { await feed.loadMore() }
        }
    }
}

private struct MarketRow: View {
    let event: Polymarket.Event
    let colors: MarketColors
    let width: CGFloat
    @Environment(AppStore.self) private var store

    var body: some View {
        let density = store.feedDensity
        NavigationLink(value: event.article) {
            VStack(alignment: .leading, spacing: density.spacing(5)) {
                HStack(spacing: 10) {
                    if let icon = event.icon {
                        Artwork(url: icon, symbol: "chart.bar", showsLoadingSkeleton: true)
                            .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    Text(event.article.title).channelText(14.5, weight: .semibold, lineHeight: 19.5)
                        .foregroundStyle(colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let amount = event.volume { volume(amount).fontWeight(.medium) }
                }
                VStack(spacing: 0) {
                    ForEach(event.outcomes.indices, id: \.self) { index in
                        outcome(event.outcomes[index], leading: index == event.leader)
                    }
                }
                .padding(.leading, width >= 460 && event.icon != nil ? 40 : 0)
            }
            .padding(.vertical, density.spacing(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("polymarket-event-\(event.id)")
    }

    private func outcome(_ outcome: Polymarket.Outcome, leading: Bool) -> some View {
        HStack(spacing: 6) {
            if let icon = outcome.icon, icon != event.icon {
                Artwork(url: icon, symbol: "circle.fill")
                    .frame(width: 16, height: 16).clipShape(RoundedRectangle(cornerRadius: 4))
            }
            Text(outcome.label)
                .channelText(12.5, weight: leading ? .medium : .regular, lineHeight: 17)
                .foregroundStyle(leading ? colors.ink : colors.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let amount = outcome.volume { volume(amount) }
            if width > 360 {
                Capsule().fill(colors.track)
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            Capsule().fill(leading ? colors.blue : colors.bar)
                                .frame(width: geometry.size.width * outcome.probability)
                        }
                    }
                    .frame(width: min(108, (width - 36) * 0.18), height: 4)
                    .accessibilityHidden(true)
            }
            Text(outcome.probability, format: .percent.precision(.fractionLength(0...2)))
                .channelText(13, weight: leading ? .semibold : .medium)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.9)
                .foregroundStyle(leading ? colors.blue : colors.muted)
                .frame(width: 55 * store.readingScale, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .frame(minHeight: store.feedDensity == .compact ? 24 : 30)
    }

    private func volume(_ value: Double) -> some View {
        Text(Polymarket.volumeLabel(value))
            .channelText(11.5).monospacedDigit().foregroundStyle(colors.muted).fixedSize()
            .accessibilityLabel("24 小时成交量 \(value.formatted(.currency(code: "USD")))")
    }
}

// Wrap chips instead of competing with the channel pager for horizontal swipes.
private struct MarketCategoryLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = layout(width: bounds.width, subviews: subviews).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var size = CGSize.zero
        var origin = CGPoint.zero
        for view in subviews {
            let chip = view.sizeThatFits(.unspecified)
            if origin.x > 0 && origin.x + chip.width > width { origin = CGPoint(x: 0, y: size.height) }
            let frame = CGRect(origin: origin, size: chip)
            frames.append(frame)
            size.width = max(size.width, frame.maxX)
            size.height = max(size.height, frame.maxY)
            origin.x = frame.maxX + 5
        }
        return (size, frames)
    }
}

private struct MarketColors {
    let ink, muted, blue, bar, track, divider: Color

    init(scheme: ColorScheme) {
        func color(_ light: Int, _ dark: Int) -> Color {
            let rgb = scheme == .dark ? dark : light
            return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
        }
        ink = color(0x252830, 0xefeff0)
        muted = color(0x666d78, 0xadb1ba)
        blue = color(0x235bcd, 0x90b6ff)
        bar = color(0x91b2ee, 0x5874a3)
        track = color(0xe9eef6, 0x333c49)
        divider = color(0xe5e8ed, 0x3b3e43)
    }
}

private extension Polymarket {
    static func volumeLabel(_ value: Double) -> String {
        "$" + value.formatted(.number.notation(.compactName)
            .precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US")))
    }
}

struct PolymarketSummary: View {
    let events: [Polymarket.Event]
    @Environment(\.colorScheme) private var scheme
    @Environment(AppStore.self) private var store

    var body: some View {
        let colors = MarketColors(scheme: scheme)
        ForEach(events) { event in
            let leader = event.outcomes[event.leader]
            NavigationLink(value: event.article) {
                HStack(spacing: 10) {
                    if let icon = event.icon {
                        Artwork(url: icon, symbol: "chart.bar", showsLoadingSkeleton: true)
                            .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.article.title).channelText(14.5, weight: .medium).lineLimit(2)
                        Text(leader.label).channelText(12).foregroundStyle(colors.muted).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(leader.probability, format: .percent.precision(.fractionLength(0...2)))
                            .channelText(16, weight: .semibold).foregroundStyle(colors.blue)
                        if let amount = event.volume {
                            Text("24h " + Polymarket.volumeLabel(amount)).channelText(11).foregroundStyle(colors.muted)
                        }
                    }.monospacedDigit().fixedSize()
                }
                .padding(.vertical, store.feedDensity.spacing(8))
                .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("featured-polymarket-" + event.id)
        }
    }
}
