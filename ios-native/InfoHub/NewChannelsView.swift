import SwiftUI

struct GithubContent: View {
    let errorHeight: CGFloat
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var period = GithubPeriod.daily
    var body: some View {
        let allPeriodsUnavailable = GithubPeriod.allCases.allSatisfy {
            store.failedGithubPeriods.contains($0) && $0.items(in: store.news["github"]).isEmpty
        }
        if allPeriodsUnavailable {
            ChannelErrorPage(height: errorHeight) { await store.refresh() }
        } else {
            periodContent
        }
    }

    private var periodContent: some View {
        VStack(alignment: .leading, spacing: store.feedDensity.spacing(20)) {
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 12) {
                        heading
                        Spacer(minLength: 0)
                        periodPicker.frame(width: 160)
                    }
                }
                VStack(alignment: .leading, spacing: 0) { heading; periodPicker }
            }
            let items = period.items(in: store.news["github"])
            let failed = store.failedGithubPeriods.contains(period)
            if failed && items.isEmpty {
                ChannelErrorPage(height: errorHeight - 96) {
                    await store.refresh()
                }
            } else if items.isEmpty {
                ChannelDataState(loading: store.loading)
            } else {
                if failed {
                    ChannelRetryButton(notice: "刷新失败，显示上次内容") { await store.refresh() }
                }
                LazyVStack(spacing: 0) { rows(items) }
            }
        }.padding(.horizontal, 20).padding(.top, store.feedDensity.spacing(16))
    }
    private func rows(_ items: [NewsItem]) -> some View {
        ForEach(items) { item in
            GithubRow(item: item, period: period)
            if item.id != items.last?.id { Divider().opacity(0.4).padding(.vertical, store.feedDensity.spacing(16)) }
        }
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Link("GitHub Trending", destination: URL(string: "https://github.com/trending")!)
                .channelHeading().foregroundStyle(.primary)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true).frame(minHeight: 44)
                .accessibilityIdentifier("github-heading").offset(y: -6)
            Text("发现近期热门的开源项目").channelText(12).foregroundStyle(.secondary)
                .offset(y: typeSize.isAccessibilitySize ? -6 : -12)
        }
    }
    private var periodPicker: some View {
        Picker("榜单周期", selection: $period) {
            ForEach(GithubPeriod.allCases) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented).frame(minHeight: 44).accessibilityIdentifier("github-period")
    }
}

private struct GithubRow: View {
    @Environment(AppStore.self) private var store
    let item: NewsItem
    let period: GithubPeriod
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var rankWidth = 26.0
    var body: some View {
        NavigationLink(value: item) {
            VStack(alignment: .leading, spacing: store.feedDensity.spacing(8)) {
                HStack(alignment: .top, spacing: 10) {
                    Text(item.rank).font(.system(.title2, design: .serif).weight(.medium)).monospacedDigit()
                        .foregroundStyle(rankColor).frame(width: rankWidth, alignment: .leading)
                        .accessibilityIdentifier("github-rank-\(period.id)-\(item.index)")
                    VStack(alignment: .leading, spacing: store.feedDensity.spacing(8)) {
                        Text(item.title).channelText(16, weight: .semibold).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("github-title-\(period.id)-\(item.index)")
                        let description = item.properties["description"].text
                        if !description.isEmpty {
                            Text(description).channelText(13, lineHeight: 19).foregroundStyle(.secondary)
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2).fixedSize(horizontal: false, vertical: true)
                        }
                        metadata
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.isAccessibilitySize { growth }
                }
                if typeSize.isAccessibilitySize { growth }
            }.frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("github-\(period.id)-\(item.index)")
    }
    private var metadata: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { language; statistics }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 6) { language; statistics }
        }
    }
    @ViewBuilder private var language: some View {
        let value = item.properties["language"].text
        if !value.isEmpty {
            Text(value).channelText(10, weight: .medium).foregroundStyle(.primary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                .overlay { Capsule().strokeBorder(Color(uiColor: .separator).opacity(0.25), lineWidth: 0.5) }
                .accessibilityIdentifier("github-language-\(period.id)-\(item.index)")
        }
    }
    private var statistics: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { stars; forks }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 6) { stars; forks }
        }.channelText(10).monospacedDigit().foregroundStyle(.secondary)
    }
    @ViewBuilder private var stars: some View {
        let value = item.properties["stars"].text
        if !value.isEmpty {
            HStack(spacing: 3) { Image(systemName: "star"); Text(value) }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(value) 星标")
        }
    }
    @ViewBuilder private var forks: some View {
        let value = item.properties["forks"].text
        if !value.isEmpty {
            HStack(spacing: 3) { Image(systemName: "arrow.triangle.branch"); Text(value) }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(value) 分叉")
        }
    }
    private var rankColor: Color {
        switch Int(item.rank) {
        case 1: return scheme == .dark ? Color(red: 1, green: 0.55, blue: 0.26) : Color(red: 0.74, green: 0.34, blue: 0.02)
        case 2: return scheme == .dark ? Color(red: 1, green: 0.69, blue: 0.29) : Color(red: 0.63, green: 0.42, blue: 0)
        case 3: return scheme == .dark ? Color(red: 1, green: 0.82, blue: 0.40) : Color(red: 0.56, green: 0.43, blue: 0)
        default: return .secondary
        }
    }
    @ViewBuilder private var growth: some View {
        let value = item.properties["starsSince"].text.components(separatedBy: " stars").first ?? ""
        if !value.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "star.fill").channelText(12)
                    .foregroundStyle(scheme == .dark ? Color(red: 196 / 255, green: 206 / 255, blue: 216 / 255) : Color(red: 88 / 255, green: 99 / 255, blue: 110 / 255))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value).channelText(10, weight: .semibold).monospacedDigit().foregroundStyle(.primary)
                    Text(period.growthTitle).channelText(10).foregroundStyle(.secondary)
                }
            }.fixedSize()
                .accessibilityElement(children: .ignore).accessibilityLabel("\(period.growthTitle) \(value) 星")
                .accessibilityIdentifier("github-growth-\(period.id)-\(item.index)")
        }
    }
}

struct AnalysisContent: View {
    @Environment(AppStore.self) private var store
    let scrollToTop: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: store.feedDensity.spacing(12)) {
            Link(destination: URL(string: "https://artificialanalysis.ai/")!) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI Model Benchmark").channelHeading()
                        Text("来自 Artificial Analysis · 智能、速度与成本").channelText(12).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    Image("channel-artificialAnalysis").renderingMode(.original).resizable().scaledToFit()
                        .frame(width: 36, height: 36).accessibilityHidden(true)
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.foregroundStyle(.primary).accessibilityIdentifier("analysis-heading")
            if store.analysis.models.isEmpty {
                ChannelDataState(loading: store.loading)
            } else {
                AnalysisCostMap(benchmark: store.analysis, scrollToTop: scrollToTop)
            }
        }.padding(.horizontal, 20).padding(.top, store.feedDensity.spacing(8))
    }
}

struct AnalysisChartView: View {
    @Environment(AppStore.self) private var store
    let chart: AnalysisChart
    @Environment(\.newsPath) private var newsPath
    @State private var selection: String?
    var body: some View {
        let maximum = chart.maximum
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chart.title).channelText(15, weight: .semibold).fixedSize()
                Spacer(minLength: 0)
                Text(chart.subtitle).channelText(11).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }.frame(minHeight: 22)
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("analysis-\(chart.id)-heading")
            LazyVStack(spacing: 0) {
                ForEach(Array(chart.points.enumerated()), id: \.element.id) { index, point in
                    pointRow(point, index: index, maximum: maximum)
                }
            }.accessibilityElement(children: .contain)
                .accessibilityValue(selection ?? "未选择模型")
                .accessibilityIdentifier("analysis-\(chart.id)-chart")
        }
    }
    private func pointRow(_ point: AnalysisChart.Point, index: Int, maximum: Double) -> some View {
        let color = analysisColor(point.color)
        return Button { open(point) } label: {
            HStack(spacing: 8) {
                Group {
                    if let asset = point.logoAsset, UIImage(named: asset) != nil {
                        Image(asset).resizable().scaledToFit().foregroundStyle(color)
                    } else {
                        Image(systemName: "cpu").resizable().scaledToFit().foregroundStyle(.secondary)
                    }
                }.frame(width: 18, height: 18).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: store.feedDensity.spacing(5)) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        modelLabel(point)
                        Spacer(minLength: 0)
                        Text(chart.formatted(point.value)).channelText(12, weight: .semibold)
                            .monospacedDigit().fixedSize()
                    }
                    bar(fraction: point.value / maximum, color: color)
                }
            }.padding(.vertical, store.feedDensity.spacing(6)).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .opacity(selection == nil || selection == point.id ? 1 : 0.75)
            .accessibilityLabel(point.label)
            .accessibilityValue("\(chart.title) \(chart.formatted(point.value))")
            .accessibilityIdentifier("analysis-\(chart.id)-point-\(index)")
    }
    @ViewBuilder private func modelLabel(_ point: AnalysisChart.Point) -> some View {
        let name = Text(point.name).channelText(13, weight: .medium)
        let variantText = point.variant
        if variantText.isEmpty {
            name
        } else {
            let variant = Text(variantText).channelText(11).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    name
                    variant
                }
                VStack(alignment: .leading, spacing: 1) {
                    name
                    variant
                }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }
    private func bar(fraction: Double, color: Color) -> some View {
        GeometryReader { geometry in
            Capsule().fill(Color.secondary.opacity(0.14)).overlay(alignment: .leading) {
                Capsule().fill(color).frame(width: max(0, geometry.size.width) * CGFloat(fraction))
            }
        }.frame(height: 4).accessibilityHidden(true)
    }
    private func open(_ point: AnalysisChart.Point) {
        selection = point.id
        if let url = point.detailsURL {
            newsPath?.wrappedValue.append(NewsItem(raw: .object(["title": .string(point.label), "url": .string(url.absoluteString)]), index: 0))
        }
    }
}

func analysisColor(_ source: String) -> Color {
    guard source.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil,
          let hex = UInt64(source.dropFirst(), radix: 16) else { return .purple }
    let red = (hex >> 16) & 255, green = (hex >> 8) & 255, blue = hex & 255
    if red == green, green == blue, red < 128 { return .primary }
    return Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
}

private struct ChannelDataState: View {
    var loading: Bool
    var body: some View {
        if loading { ProgressView("正在同步榜单…").frame(maxWidth: .infinity, minHeight: 180) }
        else { ContentUnavailableView("暂无榜单", systemImage: "chart.bar", description: Text("下拉刷新后重试")) }
    }
}

struct FeaturedContent: View {
    @Environment(AppStore.self) private var store
    let settings: OverviewSettings
    var isPreview = false
    var errorHeight: CGFloat = 360

    private var density: FeedDensity { store.feedDensity }

    private struct Group: Identifiable {
        let id: OverviewSection
        var channels: [Channel] = []
        var subscriptions: [OverviewRSSGroup] = []
    }

    private var visibleGroups: [Group] {
        settings.order.compactMap { section in
            let sources = settings.visibleChannels(in: section, catalog: store.channels)
            if section == .subscriptions {
                let feeds = OverviewRSSGroup.groups(for: sources, feeds: store.rss, items: store.items(for:))
                return feeds.isEmpty ? nil : Group(id: section, subscriptions: feeds)
            }
            let channels = sources.filter { channel in
                if channel.code == PreciousMetals.code || channel.code == Polymarket.code { return true }
                if channel.code == CodexRadar.code { return store.codexRadar != nil }
                if channel.code == "artificialAnalysis" { return store.analysis.intelligence != nil }
                return !items(for: channel).isEmpty
            }
            return channels.isEmpty ? nil : Group(id: section, channels: channels)
        }
    }

    var body: some View {
        let active = isPreview || store.selectedChannel == "featured"
        let sources = active ? settings.marketPreviews(in: store.channels) : []
        sections.task(id: sources) {
            await store.overviewMarkets.load(sources, using: store.api)
        }
    }

    @ViewBuilder private var sections: some View {
        let groups = visibleGroups
        let onlyFailedMarkets = !groups.isEmpty && groups.allSatisfy { group in
            group.subscriptions.isEmpty && group.channels.allSatisfy { store.overviewMarkets.failedWithoutPreview($0.code) }
        }
        let failed = store.catalogFailed || settings.order.contains { section in
            settings.visibleChannels(in: section, catalog: store.channels).contains { channel in
                if !channel.isRSS && channel.code == "github" { return store.failedGithubPeriods.contains(.daily) }
                return store.hasFeedError(channel)
            }
        }
        if groups.isEmpty || onlyFailedMarkets {
            if failed || onlyFailedMarkets {
                ChannelErrorPage(height: errorHeight) {
                    await store.refreshOverview(settings: settings)
                }
            } else if store.loading {
                ProgressView("正在汇集资讯…").frame(maxWidth: .infinity, minHeight: 240)
            } else {
                ContentUnavailableView("暂无资讯", systemImage: "newspaper", description: Text("下拉刷新或调整总览频道"))
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                if failed {
                    ChannelRetryButton(notice: "部分频道更新失败") { await store.refreshOverview(settings: settings) }
                        .padding(.horizontal, 20)
                }
                ForEach(groups) { group in
                    let groupInset: CGFloat = settings.showSectionTitles || group.id == groups.first?.id ? 0 : density.spacing(24)
                    if settings.showSectionTitles {
                        Text(group.id.rawValue).channelText(18, weight: .semibold)
                            .padding(.horizontal, 20).padding(.top, density.spacing(group.id == groups.first?.id ? 12 : 24))
                            .padding(.bottom, density.spacing(6))
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.subscriptions) { feed in
                        subscription(feed)
                            .padding(.horizontal, 20)
                            .padding(.top, feed.id == group.subscriptions.first?.id ? groupInset : density.spacing(16))
                    }
                    ForEach(group.channels) { channel in
                        let first = channel.id == group.channels.first?.id
                        VStack(alignment: .leading, spacing: 0) {
                            if !isArticle(channel) { sourceButton(channel).padding(.horizontal, 20) }
                            featuredItems(channel)
                        }.padding(.top, first ? groupInset : isArticle(channel) ? 0 : density.spacing(16))
                    }
                }
            }
        }
    }

    private func sourceButton(_ channel: Channel) -> some View {
        Button { store.openOverviewSource(channel) } label: {
            HStack(spacing: 8) {
                ChannelIcon(channel: channel).frame(width: 18, height: 18)
                Text(channel.title).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier("featured-open-\(channel.id)").accessibilityLabel("查看\(channel.title)频道")
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func subscription(_ feed: OverviewRSSGroup) -> some View {
        if feed.showsCovers {
            VStack(spacing: density.spacing(8)) {
                ForEach(feed.stories) { story in
                    if let cover = story.thumbnail {
                        NewsRow(item: story.item, channel: "rss", density: density, rssStyle: .article(cover),
                                source: feed.channel, isOverview: true)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                sourceButton(feed.channel)
                ForEach(Array(feed.stories.enumerated()), id: \.element.id) { offset, story in
                    NewsRow(item: story.item, channel: "rss", density: density, rssStyle: .headline(offset + 1), isOverview: true)
                        .accessibilityIdentifier("featured-rss-\(feed.id)-\(story.item.index)")
                }
            }
        }
    }

    private func isArticle(_ channel: Channel) -> Bool {
        ["sspai", "36kr", "nnGroup"].contains(channel.code)
    }
    private func items(for channel: Channel) -> [NewsItem] {
        let items = store.items(for: channel)
        switch channel.code {
        case "arena": return items.filter { $0.properties["section"].text == "rank" }
        case "xiaoyuzhou": return items.filter { $0.raw["trendType"].text == "最热榜" }
        default: return items
        }
    }
    @ViewBuilder private func marketPreview(_ code: String) -> some View {
        let markets = store.overviewMarkets
        let failed = markets.failures.contains(code)
        if failed {
            ChannelRetryButton(notice: markets.failedWithoutPreview(code) ? "加载失败" : "刷新失败，显示上次内容",
                               identifier: "featured-retry-\(code)") {
                await markets.load([code], using: store.api, refresh: true)
            }
        }
        if code == PreciousMetals.code, let quotes = markets.quotes {
            MetalQuoteSummary(quotes: quotes)
        } else if code == Polymarket.code, let events = markets.events {
            if events.isEmpty {
                Text("暂无开放的预测事件").channelText(13).foregroundStyle(.secondary)
            } else {
                PolymarketSummary(events: events)
            }
        } else if !failed {
            ProgressView().frame(maxWidth: .infinity, minHeight: 64)
        }
    }

    @ViewBuilder private func featuredItems(_ channel: Channel) -> some View {
        let items = items(for: channel)
        if channel.code == PreciousMetals.code || channel.code == Polymarket.code {
            marketPreview(channel.code).padding(.horizontal, 20)
        } else if channel.code == CodexRadar.code, let radar = store.codexRadar {
            CodexRadarSummary(radar: radar)
        } else if channel.code == "artificialAnalysis", let chart = store.analysis.intelligence {
            AnalysisChartView(chart: chart).padding(.horizontal, 20)
        } else if channel.code == "stock", !items.isEmpty {
            StockMap(items: Array(items.prefix(12)), height: 240).padding(.horizontal, 20)
                .accessibilityIdentifier("featured-stock-map")
        } else if channel.code == "tiobe", !items.isEmpty {
            TiobeRow(item: nil).padding(.horizontal, 20).padding(.vertical, density.spacing(12))
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("featured-tiobe-header")
            Divider().padding(.horizontal, 20)
            ForEach(Array(items.prefix(5))) { item in
                NewsRow(item: item, channel: channel.code, density: density, isOverview: true)
                    .accessibilityIdentifier("featured-tiobe-\(item.index)")
            }
        } else {
            ForEach(Array(items.prefix(channel.code == "sina" ? 5 : 4))) { item in
                if channel.code == "github" {
                    GithubRow(item: item, period: .daily).padding(.horizontal, 20).padding(.vertical, density.spacing(10))
                } else {
                    NewsRow(item: item, channel: channel.code, density: density,
                            source: isArticle(channel) ? channel : nil, isOverview: true)
                }
            }
        }
    }
}
