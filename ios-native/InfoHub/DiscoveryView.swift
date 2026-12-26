import CoreText
import SwiftUI
import UIKit

struct DiscoveryView: View {
    @Environment(AppStore.self) private var store
    @State private var swipe = ChannelSwipe()

    var body: some View {
        @Bindable var store = store
        let channels = store.enabledChannels
        let rail = ChannelRail(channels: channels, selection: $store.selectedChannel, swipe: swipe)
        let pages = Group {
            if channels.isEmpty {
                ContentUnavailableView("开始你的每日阅读", systemImage: "square.stack.3d.up", description: Text("到「订阅」选择感兴趣的频道"))
            } else {
                ChannelPager(channels: channels, selection: $store.selectedChannel, swipe: swipe)
            }
        }
        Group {
            if #available(iOS 26, *) {
                pages.safeAreaInset(edge: .top, spacing: 0) { rail.zIndex(1) }
            } else {
                // Give the rail its own row so scrolling content clears the status bar.
                VStack(spacing: 0) {
                    rail.accessibilityElement(children: .contain)
                    pages
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // Apply to the whole inset/page host, not just an individual page.
        .ignoresSafeArea(.container, edges: .bottom)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .navigationDestination(for: NewsItem.self) { item in
            if let url = item.url { ReaderView(url: url, title: item.title) }
        }
    }
}

// Only the selection plate observes every scroll sample. The feed and saved selection
// change once, after the user finishes or cancels the swipe.
@Observable final class ChannelSwipe {
    private(set) var page: CGFloat?
    private(set) var highlightedID: String?

    func update(page: CGFloat, channels: [Channel]) {
        guard page.isFinite, !channels.isEmpty else { return }
        let bounded = min(max(page, 0), CGFloat(channels.count - 1))
        self.page = bounded
        let id = channels[Int(bounded.rounded())].id
        if highlightedID != id { highlightedID = id }
    }

    func reset() {
        page = nil
        highlightedID = nil
    }
}

private struct ChannelRail: View {
    let channels: [Channel]
    @Binding var selection: String
    let swipe: ChannelSwipe
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @State private var rssMenuImages: [URL: UIImage] = [:]

    private var selectionAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)
    }

    private func cacheRSSMenuImage(url: URL, image: Image) {
        guard rssMenuImages[url] == nil else { return }
        rssMenuImages[url] = ChannelIcon.rssMenuImage(image, scale: displayScale)
    }

    var body: some View {
        let selectedID = swipe.highlightedID ?? channels.first { $0.id == selection }?.id ?? channels.first?.id
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(channels) { channel in
                            let id = channel.id
                            let isSelected = id == selectedID
                            Button { selection = id } label: {
                                HStack(spacing: 6) {
                                    ChannelIcon(channel: channel, onRSSImage: cacheRSSMenuImage)
                                        .environment(\.colorScheme, isSelected && id == Polymarket.code ? .dark : colorScheme)
                                        .frame(width: 20, height: 20)
                                    Text(channel.title).channelText(14)
                                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                }
                                .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Capsule())
                                .foregroundStyle(isSelected ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain).id(id)
                            .anchorPreference(key: ChannelBoundsPreference.self, value: .bounds) { [id: $0] }
                            .accessibilityIdentifier("tab-\(id)")
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 4)
                    .backgroundPreferenceValue(ChannelBoundsPreference.self) { bounds in
                        ChannelSelectionPlate(channels: channels, bounds: bounds, selectedID: selectedID,
                                              swipe: swipe, animation: selectionAnimation)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .scrollIndicators(.hidden)
                .contentShape(Rectangle())
                .accessibilityIdentifier("channel-rail-scroll")
                .backgroundPreferenceValue(ChannelBoundsPreference.self) { bounds in
                    GeometryReader { viewport in
                        Color.clear.onChange(of: selectedID) { _, id in
                            guard let id, let anchor = bounds[id] else { return }
                            let frame = viewport[anchor]
                            // A visible button only needs the plate animation.
                            guard frame.minX < -0.5 || frame.maxX > viewport.size.width + 0.5 else { return }
                            withAnimation(selectionAnimation) { proxy.scrollTo(id) }
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                .onAppear {
                    if let selectedID { proxy.scrollTo(selectedID) }
                }
            }
            ChannelMenu(channels: channels, selection: $selection, rssImages: rssMenuImages)
        }
        .onChange(of: channels) { _, enabled in
            let activeURLs = Set(enabled.compactMap(\.rssIconURL))
            rssMenuImages = rssMenuImages.filter { activeURLs.contains($0.key) }
        }
        .padding(4)
        .frame(minHeight: 52)
        // Preserve the compact navigation cap if this view is hosted outside the app root.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .glassSurface(in: Capsule())
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 8)
    }
}

private struct ChannelSelectionPlate: View {
    let channels: [Channel]
    let bounds: [String: Anchor<CGRect>]
    let selectedID: String?
    let swipe: ChannelSwipe
    let animation: Animation?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            if let selectedID, let anchor = bounds[selectedID] {
                let frame = plateFrame(in: geometry, fallback: geometry[anchor])
                Capsule().fill(Color.infoHubSelection)
                    .padding(.horizontal, 4).padding(.vertical, 3)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .animation(swipe.page == nil ? animation : nil, value: selectedID)
            }
        }
    }

    private func plateFrame(in geometry: GeometryProxy, fallback: CGRect) -> CGRect {
        guard !reduceMotion, let page = swipe.page, page < CGFloat(channels.count - 1) else { return fallback }
        let index = Int(page)
        guard let left = bounds[channels[index].id], let right = bounds[channels[index + 1].id] else { return fallback }
        let start = geometry[left], end = geometry[right]
        let fraction = page - CGFloat(index)
        return CGRect(x: start.minX + (end.minX - start.minX) * fraction, y: start.minY,
                      width: start.width + (end.width - start.width) * fraction, height: start.height)
    }
}

private struct ChannelMenu: View {
    let channels: [Channel]
    @Binding var selection: String
    let rssImages: [URL: UIImage]

    var body: some View {
        Menu {
            Picker("选择频道", selection: $selection) {
                ForEach(channels) { channel in
                    Label {
                        Text(channel.title)
                    } icon: {
                        if let image = ChannelIcon.menuImage(for: channel, rssImages: rssImages) {
                            Image(uiImage: image).accessibilityHidden(true)
                        }
                    }.tag(channel.id)
                }
            }.pickerStyle(.inline)
        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("选择频道")
            .accessibilityIdentifier("channel-menu")
    }
}

private enum ChannelBoundsPreference: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct ChannelPager: View {
    let channels: [Channel]
    let swipe: ChannelSwipe
    @Environment(\.layoutDirection) private var layoutDirection
    @Binding private var selection: String
    @State private var position: String?
    init(channels: [Channel], selection: Binding<String>, swipe: ChannelSwipe) {
        self.channels = channels; _selection = selection
        self.swipe = swipe
        _position = State(initialValue: selection.wrappedValue)
    }
    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width > 0 && geometry.size.height > 0 {
              ScrollViewReader { proxy in
                let pager = ScrollView(.horizontal) {
                    // Keep each channel's vertical scroll view alive when paging away and back.
                    HStack(spacing: 0) {
                        ForEach(channels) { channel in
                            ChannelFeed(channel: channel).equatable()
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .accessibilityHidden(channel.id != selection)
                                .id(channel.id)
                        }
                    }.scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $position)
                .scrollIndicators(.hidden)
                .contentMargins(.all, 0)
                .ignoresSafeArea(.container, edges: .bottom)
                // A saved channel can arrive after the cached pages have been laid out.
                // Reusing its existing scrollPosition ID alone doesn't move the pager on iOS 18.
                .onChange(of: channels, initial: true) { _, channels in
                    swipe.reset()
                    if channels.contains(where: { $0.id == selection }) {
                        proxy.scrollTo(selection, anchor: .leading)
                    }
                }
                if #available(iOS 18.0, *) {
                    pager
                        .onScrollPhaseChange { _, phase, context in
                            switch phase {
                            case .interacting, .decelerating:
                                swipe.update(page: page(in: context.geometry), channels: channels)
                            case .idle:
                                if swipe.page != nil {
                                    swipe.update(page: page(in: context.geometry), channels: channels)
                                    publishSelection(swipe.highlightedID)
                                    swipe.reset()
                                }
                            default: break
                            }
                        }
                        .onScrollGeometryChange(for: CGFloat.self) { page(in: $0) } action: { _, page in
                            if swipe.page != nil { swipe.update(page: page, channels: channels) }
                        }
                } else {
                    pager.onChange(of: position) { _, id in publishSelection(id) }
                }
              }
            }
        }
        .onChange(of: selection) { _, id in
            swipe.reset()
            if position != id { position = id }
        }
        .onDisappear { swipe.reset() }
    }

    @available(iOS 18.0, *)
    private func page(in geometry: ScrollGeometry) -> CGFloat {
        let width = geometry.containerSize.width
        guard width > 0 else { return .nan }
        let offset = geometry.contentOffset.x + geometry.contentInsets.leading
        return (layoutDirection == .rightToLeft ? geometry.contentSize.width - width - offset : offset) / width
    }

    private func publishSelection(_ id: String?) {
        if let id, id != selection, channels.contains(where: { $0.id == id }) { selection = id }
    }
}

struct ChannelLoadingView: View {
    var body: some View {
        ProgressView("正在汇集最新资讯…")
            .frame(maxWidth: .infinity, minHeight: 300)
            .accessibilityIdentifier("channel-loading")
    }
}

struct ChannelFeed: View, Equatable {
    let channel: Channel
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.channel == rhs.channel }
    @AppStorage private var rssViewMode: String
    init(channel: Channel) {
        self.channel = channel
        _rssViewMode = AppStorage(wrappedValue: "list", "native.rssViewMode.\(channel.id)")
    }
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appFooterHeight) private var footerHeight
    @State private var arenaSection = "rank"
    @State private var showsBackToTop = false
    @State private var rssShowsTime = false
    @StateObject private var scrollController = FeedScrollController()
    private var density: FeedDensity { store.feedDensity }
    private var fillsViewport: Bool {
        !channel.isRSS && (channel.code == "stock" || channel.code == PreciousMetals.code)
    }
    private var topInset: CGFloat { channel.code == "history" ? density.spacing(20) : 4 }
    private var readingClearance: CGFloat {
        if channel.isRSS || channel.code == "featured" { return 116 }
        // Together with the feed's 24pt inset, clear the 44pt back-to-top button and its 12pt gap.
        if channel.code == "artificialAnalysis" { return 32 }
        return fillsViewport ? 0 : 16
    }
    @ViewBuilder
    var body: some View {
      Group {
          GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) { feedContent(viewportSize: viewport.size) }
                        .background(FeedScrollAnchor(controller: scrollController).frame(width: 0, height: 0))
                        .padding(.top, topInset).padding(.bottom, fillsViewport ? 0 : 24)
                        .id("feed-top-\(channel.id)")
                        .onGeometryChange(for: Bool.self) { geometry in
                            geometry.frame(in: .named("feed-scroll-\(channel.id)")).minY < -240
                        } action: { showsBackToTop = $0 }
                }
                .coordinateSpace(name: "feed-scroll-\(channel.id)")
                // Viewport-sized charts already budget for the footer.
                .avoidsAppFooter(readingClearance: readingClearance)
                .background((channel.isRSS && rssViewMode == "card" && colorScheme == .light ? Color(white: 0.975) : Color(uiColor: .systemBackground)).ignoresSafeArea())
                .refreshable {
                    if channel.code == "featured" && !channel.isRSS {
                        await store.refreshOverview()
                    } else if channel.code == Polymarket.code && !channel.isRSS {
                        await store.polymarket.refresh()
                    } else if channel.code == PreciousMetals.code && !channel.isRSS {
                        await store.metals.refresh(using: store.api)
                    } else {
                        await store.refresh()
                    }
                }
                .accessibilityIdentifier("feed-\(channel.id)")
                .accessibilityValue(density.title)
                .overlay(alignment: .bottomTrailing) {
                  VStack(spacing: 8) {
                    if showsBackToTop {
                        Button {
                            let useProxy: Bool
                            if channel.isRSS {
                                scrollController.stopScrolling()
                                useProxy = true
                            } else {
                                useProxy = !scrollController.scrollToTop(animated: !reduceMotion)
                            }
                            if useProxy {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                    proxy.scrollTo("feed-top-\(channel.id)", anchor: .top)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.to.line")
                                .font(.body.weight(.medium)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain).glassSurface(in: Circle())
                        .accessibilityLabel("回到顶部")
                        .accessibilityIdentifier("back-to-top-\(channel.id)")
                    }
                    if channel.code == "featured", !channel.isRSS {
                        OverviewEditorButton().glassSurface(in: Circle())
                    } else if channel.isRSS && !(store.hasFeedError(channel) && !hasSavedContent) {
                        Button {
                            let visibleItem = scrollController.visibleRSSItemID
                            rssViewMode = rssViewMode == "card" ? "list" : "card"
                            if let visibleItem { DispatchQueue.main.async { proxy.scrollTo(visibleItem, anchor: .top) } }
                        } label: {
                            Image(systemName: rssViewMode == "card" ? "list.bullet" : "rectangle.grid.1x2")
                                .font(.body.weight(.medium)).frame(width: 44, height: 44).contentShape(Circle())
                        }.buttonStyle(.plain).glassSurface(in: Circle())
                            .accessibilityLabel(rssViewMode == "card" ? "切换列表视图" : "切换卡片视图")
                            .accessibilityIdentifier("rss-view-toggle-\(channel.id)")
                    }
                  }.padding(.trailing, 20).padding(.bottom, footerHeight + 12)
                }
            }
          }
      }.onChange(of: channel.isRSS ? store.rss[channel.rssURL]["items"] : .null, initial: true) { _, _ in
          guard channel.isRSS else { return }
          rssShowsTime = rssItemsShareDay(store.items(for: channel))
      }
    }
    @ViewBuilder private func feedContent(viewportSize: CGSize) -> some View {
        // Reading clearance is for scrollable lists, not full-page error alignment.
        let errorHeight = viewportSize.height - footerHeight - 2 * topInset
        if channel.code == "featured", !channel.isRSS {
            FeaturedContent(settings: store.overviewSettings, errorHeight: errorHeight)
        } else if channel.code == "github", !channel.isRSS {
            GithubContent(errorHeight: errorHeight)
        } else if channel.code == Polymarket.code, !channel.isRSS {
            PolymarketContent(feed: store.polymarket, width: viewportSize.width, errorHeight: errorHeight)
        } else if channel.code == PreciousMetals.code, !channel.isRSS {
            PreciousMetalsView(feed: store.metals,
                               availableHeight: max(0, viewportSize.height - footerHeight - topInset),
                               errorHeight: errorHeight)
        } else if store.hasFeedError(channel) && !hasSavedContent {
            ChannelErrorPage(height: errorHeight) { await store.refresh() }
        } else {
            if store.hasFeedError(channel) {
                ChannelRetryButton(notice: "刷新失败，显示上次内容") { await store.refresh() }
            }
            loadedContent(viewportSize: viewportSize)
        }
    }

    private var hasSavedContent: Bool {
        if !channel.isRSS {
            if channel.code == "artificialAnalysis" { return !store.analysis.models.isEmpty }
            if channel.code == CodexRadar.code { return store.codexRadar != nil }
        }
        return !store.items(for: channel).isEmpty
    }

    @ViewBuilder private func loadedContent(viewportSize: CGSize) -> some View {
        if channel.code == "artificialAnalysis", !channel.isRSS {
            AnalysisContent {
                _ = scrollController.scrollToTop(animated: !reduceMotion)
            }
        } else if channel.code == CodexRadar.code, !channel.isRSS {
            CodexRadarContent()
        } else {
            if channel.code == "arena" {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            HStack(spacing: 0) {
                                arenaTitle.fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 12)
                                arenaPicker.frame(width: 148)
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            arenaTitle
                            arenaPicker
                        }
                    }
                    Text("基于真实 Agent Mode 任务数据，模型通过随机分配参与评测。榜单综合任务成功、用户反馈、纠错能力与工具调用表现，衡量其在实际工作场景中的综合能力。")
                        .channelText(12, lineHeight: 18).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("arena-description")
                }
                .padding(.bottom, density.spacing(6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, density.spacing(8))
            }
            let feedItems = store.items(for: channel)
            let items = channel.code == "arena" ? feedItems.filter { $0.properties["section"].text == arenaSection } : feedItems
            if items.isEmpty {
                if store.loading { ChannelLoadingView() }
                else { ContentUnavailableView("暂无资讯", systemImage: "newspaper", description: Text("下拉刷新，或选择其他频道")) }
            } else if channel.code == "stock" {
                VStack(spacing: 0) {
                    Text("*更新于 \(items.first?.stockUpdateTime ?? "未知时间") 北京")
                        .channelText(12).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 20).padding(.vertical, density.spacing(12)).accessibilityIdentifier("stock-updated")
                    StockMap(items: items).padding(.horizontal, 16)
                }
                // The measured footer already includes its top inset; reserve only the feed's top clearance.
                .frame(height: max(0, viewportSize.height - footerHeight - topInset))
            } else {
                if channel.code == ApplePodcasts.code && !channel.isRSS {
                    Text("中国区热门单集").channelText(14, weight: .medium).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20).padding(.top, density.spacing(16))
                        .accessibilityAddTraits(.isHeader)
                }
                if channel.code == "tiobe" {
                    TiobeRow(item: nil).padding(.horizontal, 20).padding(.vertical, density.spacing(12))
                    Divider().padding(.horizontal, 20)
                }
                let isRSS = channel.isRSS
                // Capture the mode as a value so iOS 18 refreshes visible lazy rows when it changes.
                let showsCards = isRSS && rssViewMode == "card"
                let showsDividers = !isRSS && ["zhihu", "sspai", "nnGroup", "tiobe", "arena"].contains(channel.code)
                let lastItemID = items.last?.id
                ForEach(items) { item in
                    let row = feedRow(item, showsCard: showsCards, showsTime: rssShowsTime, viewportWidth: viewportSize.width)
                    if isRSS {
                        row
                            .onGeometryChange(for: Bool.self) { geometry in
                                let frame = geometry.frame(in: .named("feed-scroll-\(channel.id)"))
                                // Include the feed's 4pt top inset when identifying the first row.
                                return frame.minY <= 5 && frame.maxY > 5
                            } action: { isVisibleAtTop in
                                if isVisibleAtTop { scrollController.visibleRSSItemID = item.id }
                            }
                    } else {
                        row
                    }
                    if showsDividers, item.id != lastItemID {
                        Divider().opacity(0.45).padding(.horizontal, 20)
                    }
                }
                if channel.code == "arena" {
                    Link("View on arena.ai", destination: URL(string: "https://arena.ai/leaderboard/agent")!)
                        .channelText(12).foregroundStyle(.secondary).frame(minHeight: 44).padding(.top, 12)
                }
            }
        }
    }
    @ViewBuilder private func feedRow(_ item: NewsItem, showsCard: Bool, showsTime: Bool, viewportWidth: CGFloat) -> some View {
        if showsCard {
            RSSCard(item: item, feedURL: store.rss[channel.rssURL]["originLink"].text.nilIfEmpty ?? channel.rssURL,
                    showsTime: showsTime, viewportWidth: viewportWidth)
                .padding(.horizontal, RSSCard.horizontalInset).padding(.vertical, density.spacing(5))
                .accessibilityIdentifier("rss-card-\(channel.id)-\(item.index)")
        } else {
            NewsRow(item: item, channel: channel.isRSS ? "rss" : channel.code, density: density, rssShowsTime: showsTime)
                .accessibilityIdentifier("news-\(channel.code)-\(item.index)")
        }
    }
    private var arenaTitle: some View {
        Link(destination: URL(string: "https://arena.ai/blog/agent-arena-methodology/")!) {
            Text("Agent Arena").channelText(24, family: "MartinaPlantijn-Light").tracking(-0.72)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("查看评测方法")
    }
    private var arenaPicker: some View {
        Picker("排行榜", selection: $arenaSection) {
            Text("Models").tag("rank")
            Text("Labs").tag("lab")
        }
        .pickerStyle(.segmented).frame(minHeight: 44)
    }
}

func rssItemsShareDay(_ items: [NewsItem]) -> Bool {
    let dates = items.compactMap(\.publicationDate)
    return dates.count == items.count && dates.first.map { first in dates.allSatisfy { Calendar.current.isDate($0, inSameDayAs: first) } } == true
}

struct MarketChannelHeader<Legend: View>: View {
    let title: String
    let subtitle: String
    let fetchedAt: Date?
    let accent: Color
    let muted: Color
    var centersUpdateTime = false
    @ViewBuilder let legend: () -> Legend
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            heading
            if centersUpdateTime { updateTime }
        }
        .frame(minHeight: 44, alignment: .topLeading)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Capsule().fill(accent).frame(width: 3, height: 19 * store.readingScale)
                Text(title).channelHeading().lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if !centersUpdateTime { updateTime }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(subtitle).channelText(12).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !centersUpdateTime {
                    Spacer(minLength: 0)
                    legend()
                }
            }
            .padding(.leading, 11)
        }
    }

    @ViewBuilder private var updateTime: some View {
        if let fetchedAt {
            Text("\(marketUpdateTime.string(from: fetchedAt)) 更新")
                .channelText(11).monospacedDigit().fixedSize().foregroundStyle(muted)
        }
    }
}

private let marketUpdateTime: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
    formatter.dateFormat = "MM/dd HH:mm"
    return formatter
}()

// Use the app's fixed text baseline with the original reading-size multipliers.
private struct ChannelTextStyle: ViewModifier {
    @Environment(AppStore.self) private var store
    @ScaledMetric private var size: CGFloat
    let leading: CGFloat
    let weight: Font.Weight
    let family: String?
    init(_ size: CGFloat, weight: Font.Weight, lineHeight: CGFloat?, family: String?) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
        leading = (lineHeight ?? size * 1.4) / size
        self.weight = weight; self.family = family
    }
    func body(content: Content) -> some View {
        let points = size * store.readingScale
        let font = family.map { Font.custom($0, fixedSize: points) } ?? .system(size: points, weight: weight)
        let metrics = family.flatMap { UIFont(name: $0, size: points) } ?? .systemFont(ofSize: points)
        content.font(font).lineSpacing(max(0, points * leading - metrics.lineHeight))
    }
}

private struct PodcastMetadataLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

extension View {
    func channelHeading() -> some View {
        channelText(20, weight: .semibold)
            .tracking(-0.5)
            .accessibilityAddTraits(.isHeader)
    }

    func channelText(_ size: CGFloat, weight: Font.Weight = .regular, lineHeight: CGFloat? = nil, family: String? = nil) -> some View {
        modifier(ChannelTextStyle(size, weight: weight, lineHeight: lineHeight, family: family))
    }

    fileprivate func rssCardSurface() -> some View { modifier(RSSCardSurface()) }
}

// Keep overview covers at 3:2 while longer text determines the row height independently.
struct OverviewArticleLayout: Layout {
    var coverFirst = true
    var spacing: CGFloat = 14
    var coverTopInset: CGFloat = 0
    var coverWidth: CGFloat = 140

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        let copy = subviews[coverFirst ? 1 : 0]
        let width = max(coverWidth + spacing, proposal.width ?? coverWidth + spacing + copy.sizeThatFits(.unspecified).width)
        let copySize = copy.sizeThatFits(ProposedViewSize(width: width - coverWidth - spacing, height: nil))
        return CGSize(width: width, height: max(copySize.height, coverTopInset + coverWidth / 1.5))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
            return
        }
        let copyWidth = max(0, bounds.width - coverWidth - spacing)
        let copyProposal = ProposedViewSize(width: copyWidth, height: nil)
        let copy = subviews[coverFirst ? 1 : 0]
        // The source button's invisible top padding shifts the visible text center down.
        // Keep its full hit area and align the cover to the visible content.
        let visibleCenterY = bounds.midY + coverTopInset / 2
        copy.place(at: CGPoint(x: coverFirst ? bounds.minX + coverWidth + spacing : bounds.minX,
                               y: bounds.midY),
                   anchor: .leading, proposal: copyProposal)
        subviews[coverFirst ? 0 : 1].place(
            at: CGPoint(x: coverFirst ? bounds.minX : bounds.maxX - coverWidth, y: visibleCenterY),
            anchor: .leading, proposal: ProposedViewSize(width: coverWidth, height: coverWidth / 1.5)
        )
    }
}

private func rssPublicationText(_ date: Date?, showsTime: Bool) -> String {
    guard let date else { return "" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = showsTime ? "HH:mm" : "MM-dd"
    return formatter.string(from: date)
}

private struct RSSCardSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        content.background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct RSSCard: View {
    static let horizontalInset: CGFloat = 16
    @Environment(AppStore.self) private var store

    let item: NewsItem
    let feedURL: String
    let showsTime: Bool
    let viewportWidth: CGFloat
    var body: some View {
        let density = store.feedDensity
        let contentInset = density.spacing(12)
        let coverFraction: CGFloat = density == .compact ? 0.32 : 0.4
        NavigationLink(value: item) {
            let thumbnail = item.rssThumbnail(feedURL: feedURL)
            HStack(spacing: density.spacing(14)) {
                if let thumbnail {
                    Color.clear
                        .aspectRatio(1.5, contentMode: .fit)
                        .containerRelativeFrame(.horizontal) { width, _ in
                            min(168, max(0, width - 2 * (Self.horizontalInset + contentInset)) * coverFraction)
                        }
                        .overlay {
                            Artwork(url: thumbnail, symbol: "photo", showsLoadingSkeleton: true)
                        }
                        .clipShape(.rect(cornerRadius: 8, style: .continuous))
                }
                let parts = item.rssTitleParts
                let date = rssPublicationText(item.publicationDate, showsTime: showsTime)
                let summary = item.rssCardSummary
                VStack(alignment: .leading, spacing: density.spacing(6)) {
                    if let topic = parts.topic {
                        HStack(spacing: 6) {
                            Circle().fill(.orange).frame(width: 5, height: 5).accessibilityHidden(true)
                            Text(topic).lineLimit(1)
                        }.channelText(11, lineHeight: 14).foregroundStyle(.secondary)
                    }
                    if thumbnail == nil, !date.isEmpty {
                        RSSHeadlineWithTimestamp(headline: parts.headline, date: date,
                                                 width: viewportWidth - 2 * (Self.horizontalInset + contentInset))
                    } else {
                        Text(parts.headline).channelText(15, lineHeight: 22)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    if !summary.isEmpty {
                        Text(summary).channelText(12, lineHeight: 17).foregroundStyle(.secondary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    if thumbnail != nil, !date.isEmpty {
                        Label(date, systemImage: "clock").channelText(11, lineHeight: 14)
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(contentInset).frame(maxWidth: .infinity, minHeight: density == .compact ? 56 : 72, alignment: .leading)
                .rssCardSurface()
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .contextMenu { if let url = item.url { ShareLink(item: url, subject: Text(item.title)); Link("在浏览器打开", destination: url) } }
    }
}

private struct RSSHeadlineWithTimestamp: View {
    let headline: String
    let date: String
    let width: CGFloat
    @Environment(AppStore.self) private var store
    @ScaledMetric(relativeTo: .body) private var headlineSize = 15.0
    @ScaledMetric(relativeTo: .body) private var tagSize = 11.0
    private let tagSpacing: CGFloat = 8
    private let tagInset: CGFloat = 6

    var body: some View {
        let title = headline.split(whereSeparator: \.isNewline).joined(separator: " ")
        let scale = store.readingScale
        let font = UIFont.systemFont(ofSize: headlineSize * scale)
        let tagFont = UIFont.monospacedDigitSystemFont(ofSize: tagSize * scale, weight: .regular)
        let reservedWidth = (date as NSString).size(withAttributes: [.font: tagFont]).width + 2 * tagInset + tagSpacing
        let lines = headlineLines(title, font: font, reservedWidth: reservedWidth)

        VStack(alignment: .leading, spacing: max(0, font.pointSize * 22 / 15 - font.lineHeight)) {
            if !lines.first.isEmpty {
                Text(verbatim: lines.first).font(.system(size: font.pointSize)).lineLimit(1)
            }
            HStack(alignment: .center, spacing: tagSpacing) {
                if !lines.last.isEmpty {
                    Text(verbatim: lines.last).font(.system(size: font.pointSize)).lineLimit(1)
                }
                Text(date).font(.system(size: tagFont.pointSize)).monospacedDigit()
                    .foregroundStyle(.secondary).fixedSize()
                    .padding(.horizontal, tagInset).padding(.vertical, 2)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(headline), \(date)"))
    }

    private func headlineLines(_ title: String, font: UIFont, reservedWidth: CGFloat) -> (first: String, last: String) {
        let text = NSAttributedString(string: title, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(text)
        let taggedLineLength = CTTypesetterSuggestLineBreak(typesetter, 0, max(1, width - reservedWidth - 1))
        if taggedLineLength == text.length { return ("", title) }

        // Keep text on the tagged line even when the headline fits by itself on one line.
        let fullLineLength = CTTypesetterSuggestLineBreak(typesetter, 0, max(1, width - 1))
        let splitOffset = fullLineLength < text.length ? fullLineLength : taggedLineLength
        let split = String.Index(utf16Offset: splitOffset, in: title)
        return (title[..<split].trimmingCharacters(in: .whitespaces), title[split...].trimmingCharacters(in: .whitespaces))
    }
}

struct NewsRow: View {
    enum RSSStyle {
        case list
        case headline(Int)
        case article(URL)
    }

    let item: NewsItem
    let channel: String
    var density: FeedDensity = .standard
    var rssShowsTime = false
    var rssStyle: RSSStyle = .list
    var source: Channel? = nil
    var isOverview = false
    @Environment(AppStore.self) private var store
    @Environment(PodcastPlayer.self) private var player
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var rankDiameter = 22.0
    @ScaledMetric(relativeTo: .body) private var sourceFontSize = 11.0
    private var overviewCoverWidth: CGFloat { density == .compact ? 112 : 140 }
    private var overviewCoverTopInset: CGFloat {
        let points = sourceFontSize * store.readingScale
        // Trim the source button's invisible top padding, not its 44pt touch target.
        return max(0, (44 - max(15, UIFont.systemFont(ofSize: points).lineHeight)) / 2)
    }
    private var titleSize: CGFloat {
        if channel == "rss" { return 15 }
        return ["36kr", "nnGroup", "bilibili"].contains(channel) ? 14 : channel == "arena" ? 13 : 16
    }
    private var titleWeight: Font.Weight { ["36kr", "nnGroup"].contains(channel) ? .medium : channel == "arena" ? .semibold : .regular }
    private var titleLineHeight: CGFloat {
        switch channel {
        case "sina", "zhihu", "sspai", "xiaoyuzhou": return 24
        case "36kr": return 21
        case "nnGroup", "history": return 20
        case "bilibili": return 18
        case "arena": return 16
        default: return titleSize * 1.4
        }
    }
    private var title: some View {
        var text = AttributedString(item.title)
        if channel == "sspai", item.raw["morningPaper"].flag, let prefix = text.range(of: "派早报") {
            text[prefix].foregroundColor = Color(red: 223 / 255, green: 72 / 255, blue: 73 / 255)
        }
        if channel == "rss", source == nil, let topic = item.rssTitleParts.topic,
           let prefix = text.range(of: "[\(topic)]") {
            text[prefix].foregroundColor = colorScheme == .dark ? Color(red: 1, green: 0.69, blue: 0.41) : Color(red: 0.65, green: 0.36, blue: 0.13)
        }
        return Text(text).channelText(titleSize, weight: titleWeight, lineHeight: titleLineHeight)
            .accessibilityIdentifier("\(channel)-title-\(item.index)")
    }
    var body: some View {
        row
        .contextMenu { if let url = item.url { ShareLink(item: url, subject: Text(item.title)); Link("在浏览器打开", destination: url) } }
    }
    private var minimumRowHeight: CGFloat {
        guard case .headline = rssStyle, !dynamicTypeSize.isAccessibilitySize, store.readingSize != "large" else { return 44 }
        return density == .compact ? 36 : 40
    }
    private var verticalInset: CGFloat {
        switch channel {
        case "rss", "history": return 0
        case "sina" where isOverview && !dynamicTypeSize.isAccessibilitySize: return 0
        case "sina": return density == .compact ? 0 : density == .spacious ? 12 : 2
        default: return density.spacing(source != nil ? 8 : density == .spacious ? 24 : 16)
        }
    }
    private var row: some View {
        HStack(alignment: .center, spacing: 10) {
            if source != nil {
                content.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, verticalInset)
            } else {
                NavigationLink(value: item) {
                    content.padding(.vertical, verticalInset)
                        .frame(maxWidth: .infinity, minHeight: minimumRowHeight, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if item.audio != nil {
                let current = player.item?.id == item.id
                let playing = current && player.isPlaying
                Button {
                    if player.item?.id == item.id { player.toggle() } else { player.play(item) }
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 16))
                        .foregroundStyle(playing ? Color.orange : .primary)
                        .frame(width: 36, height: 36).background(playing ? Color.orange.opacity(0.12) : Color(uiColor: .quaternarySystemFill), in: Circle())
                        .overlay {
                            Circle().trim(from: 0, to: current && player.duration > 0 ? min(1, max(0, player.position / player.duration)) : 0)
                                .stroke(.orange, lineWidth: 2).rotationEffect(.degrees(-90)).accessibilityHidden(true)
                        }.frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(playing ? "暂停" : "播放")
            } else if channel == ApplePodcasts.code, let url = item.url {
                Link(destination: url) {
                    Image(systemName: "arrow.up.right").font(.system(size: 15, weight: .medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("在 Apple Podcasts 播放")
            }
        }.padding(.horizontal, channel == "rss" && isOverview ? 0 : channel == "history" ? 24 : 20)
    }
    @ViewBuilder private func articleCopy<Copy: View>(@ViewBuilder _ copy: () -> Copy) -> some View {
        if let source {
            VStack(alignment: .leading, spacing: 0) {
                Button { store.openOverviewSource(source) } label: {
                    HStack(spacing: 6) {
                        ChannelIcon(channel: source).frame(width: 15, height: 15)
                        Text(source.title).channelText(11).foregroundStyle(.secondary).lineLimit(source.isRSS ? 1 : nil)
                    }.frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("查看\(source.title)频道")
                    .accessibilityIdentifier("featured-source-\(source.id)-\(item.index)")
                NavigationLink(value: item) { copy().contentShape(Rectangle()) }.buttonStyle(.plain)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else { copy() }
    }
    @ViewBuilder private func articleCover<Cover: View>(@ViewBuilder _ cover: () -> Cover) -> some View {
        if let source {
            NavigationLink(value: item) { cover() }.buttonStyle(.plain)
                .accessibilityLabel("阅读\(item.title)")
                .accessibilityIdentifier("featured-cover-\(source.id)-\(item.index)")
        } else { cover() }
    }
    private func articleThumbnail<Cover: View>(width: CGFloat, height: CGFloat, cornerRadius: CGFloat, @ViewBuilder _ cover: () -> Cover) -> some View {
        let thumbnail = cover()
        return articleCover {
            // Summary covers retain a common landscape ratio regardless of headline length.
            Color.clear.frame(width: source == nil ? width : overviewCoverWidth,
                              height: source == nil ? height : overviewCoverWidth / 1.5).overlay {
                GeometryReader { geometry in
                    thumbnail.frame(width: geometry.size.width, height: geometry.size.height)
                        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
                }
            }.clipped().contentShape(Rectangle())
        }
    }
    @ViewBuilder private var content: some View {
        if channel == "sina" {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: density.spacing(5)) {
                    rank
                    title.lineLimit(isOverview ? nil : 1).fixedSize(horizontal: false, vertical: true)
                    sinaHeat
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                let headlineLimit = isOverview ? (density == .spacious ? nil : 3) : 1
                HStack(alignment: .center, spacing: 12) {
                    rank
                    title.lineLimit(headlineLimit).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    sinaHeat.fixedSize(horizontal: true, vertical: false)
                }.frame(minHeight: 44)
            }
        } else if channel == "tiobe" {
            TiobeRow(item: item)
        } else if channel == "arena" {
            ArenaRow(item: item)
        } else if channel == "history" {
            HStack(alignment: .top, spacing: 12) {
                Circle().fill(Color(red: 0.89, green: 0.40, blue: 0.01)).frame(width: 8, height: 8).padding(.top, 6).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: density.spacing(8)) {
                    Text(item.raw["year"].text + "年").channelText(14).foregroundStyle(.secondary)
                    title.fixedSize(horizontal: false, vertical: true)
                    if !item.summary.isEmpty {
                        Text(item.summary).channelText(14, lineHeight: 20).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.bottom, density.spacing(24)).background(alignment: .leading) {
                Rectangle().fill(Color(uiColor: .separator).opacity(0.45)).frame(width: 1).offset(x: 4).accessibilityHidden(true)
            }
        } else if channel == "rss" {
            rssContent
        } else if channel == "sspai", density != .spacious, !dynamicTypeSize.isAccessibilitySize {
            // Keep the original image-left reading layout; density changes composition, not type size.
            articleLayout() {
                if item.image != nil {
                    articleThumbnail(width: density == .compact || source != nil ? 88 : 132,
                                     height: density == .compact || source != nil ? 66 : 96, cornerRadius: 10) {
                        Artwork(url: item.image, symbol: "photo")
                    }
                }
                articleCopy {
                    VStack(alignment: .leading, spacing: density.spacing(12)) {
                        title.lineLimit(2).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                        editorialMetadata
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.fixedSize(horizontal: false, vertical: source != nil)
        } else if ["sspai", "bilibili", "36kr"].contains(channel), density == .spacious || dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: density.spacing(12)) {
                if item.image != nil {
                    articleCover {
                        GeometryReader { geometry in
                            Artwork(url: item.image, symbol: channel == "bilibili" ? "play.rectangle" : "photo")
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                        }.aspectRatio(source != nil ? 3 / 2 : density == .spacious ? 4 / 3 : 16 / 9, contentMode: .fit)
                    }
                }
                articleCopy {
                    VStack(alignment: .leading, spacing: density.spacing(12)) {
                        title.lineLimit(dynamicTypeSize.isAccessibilitySize || density == .spacious ? nil : 3)
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("\(channel)-title-\(item.index)")
                        if channel == "36kr" { krMetadata } else { editorialMetadata }
                        if !isOverview, !item.summary.isEmpty, channel != "sspai" || density == .spacious {
                            Text(item.summary).channelText(channel == "36kr" ? 12 : 14, lineHeight: channel == "36kr" ? 16 : 20)
                                .foregroundStyle(.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 4)
                                .accessibilityIdentifier("\(channel)-summary-\(item.index)")
                        }
                    }
                }
            }
        } else if channel == "bilibili" {
            HStack(alignment: .center, spacing: 10) {
                Artwork(url: item.image, symbol: "play.rectangle")
                    .frame(width: density == .compact ? 108 : 150, height: density == .compact ? 66 : 90)
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: density.spacing(8)) {
                    title.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    editorialMetadata
                }.frame(maxWidth: .infinity, minHeight: density == .compact ? 66 : 90, alignment: .leading)
            }
        } else if channel == "36kr" {
            articleLayout() {
                articleThumbnail(width: density == .compact || source != nil ? 108 : 160,
                                 height: density == .compact || source != nil ? 72 : 100, cornerRadius: 10) {
                    if item.image != nil {
                        Artwork(url: item.image)
                    } else {
                        Image("channel-36kr").resizable().scaledToFit().frame(width: 28, height: 28)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.quaternary).accessibilityHidden(true)
                    }
                }
                articleCopy {
                    VStack(alignment: .leading, spacing: density.spacing(8)) {
                        title.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if !isOverview, !item.summary.isEmpty {
                            Text(item.summary).channelText(12, lineHeight: 16).foregroundStyle(.secondary).lineLimit(1)
                                .accessibilityIdentifier("36kr-summary-\(item.index)")
                        }
                        krMetadata
                    }.frame(maxWidth: .infinity, minHeight: source != nil ? 0 : density == .compact ? 72 : 100, alignment: .leading)
                }
            }.fixedSize(horizontal: false, vertical: source != nil)
        } else if channel == "xiaoyuzhou" || channel == ApplePodcasts.code {
            HStack(alignment: .center, spacing: 14) {
                if !dynamicTypeSize.isAccessibilitySize {
                    let size: CGFloat = density == .compact || channel == ApplePodcasts.code ? 60 : 90
                    Artwork(url: item.image, symbol: "headphones").frame(width: size, height: size)
                        .clipShape(.rect(cornerRadius: channel == ApplePodcasts.code ? 10 : 4))
                }
                VStack(alignment: .leading, spacing: density.spacing(6)) {
                    title.lineLimit(dynamicTypeSize.isAccessibilitySize || density == .spacious ? nil : 2).fixedSize(horizontal: false, vertical: true).foregroundStyle(.primary)
                    if channel == ApplePodcasts.code {
                        HStack(spacing: 8) {
                            Label(item.raw["author"].text, systemImage: "person").lineLimit(1).layoutPriority(-1)
                            if item.raw["duration"].number > 0 { Label(item.durationText, systemImage: "clock").fixedSize() }
                            if let date = item.publicationDate {
                                Label(ApplePodcasts.releaseLabel(for: date), systemImage: "calendar").fixedSize()
                            }
                        }.labelStyle(PodcastMetadataLabelStyle()).channelText(12)
                    } else {
                        Label(item.raw["author"].text, systemImage: "person").lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        Label(item.durationText, systemImage: "clock")
                    }
                }.channelText(14).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }.foregroundStyle(.primary)
        } else if channel == "doubanMovie" {
            HStack(alignment: .center, spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize { rank }
                Artwork(url: item.image, symbol: "film").frame(width: density == .compact ? 56 : 80, height: density == .compact ? 84 : 120)
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: density.spacing(12)) {
                    if dynamicTypeSize.isAccessibilitySize { rank }
                    title.lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    Text([item.raw["publishDate"].text, item.raw["region"].text, item.raw["type"].text].filter { !$0.isEmpty }.joined(separator: " / "))
                        .channelText(12).foregroundStyle(.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    movieRating
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
            }
        } else if channel == "nnGroup" {
            articleLayout(coverFirst: false, spacing: 12) {
                articleCopy {
                    VStack(alignment: .leading, spacing: density.spacing(6)) {
                        title.lineLimit(dynamicTypeSize.isAccessibilitySize || density == .spacious ? nil : 2).fixedSize(horizontal: false, vertical: true)
                        Text([item.raw["publishDate"].text, item.raw["consumingTime"].text].filter { !$0.isEmpty }.joined(separator: " | "))
                            .channelText(14).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if !isOverview, !item.summary.isEmpty {
                            Text(item.summary).channelText(14, lineHeight: 20).foregroundStyle(.secondary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize || density == .spacious ? nil : 3).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("nnGroup-summary-\(item.index)")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if let image = item.image, !dynamicTypeSize.isAccessibilitySize {
                    articleThumbnail(width: density == .compact ? 88 : 120,
                                     height: density == .compact ? 66 : 88, cornerRadius: 4) {
                        Artwork(url: image).overlay {
                                Image(systemName: "play.fill").font(.system(size: 16)).foregroundStyle(.white)
                                    .frame(width: 36, height: 36).background(.black.opacity(0.5), in: Circle()).accessibilityHidden(true)
                            }
                    }
                }
            }.fixedSize(horizontal: false, vertical: source != nil)
        } else {
            HStack(alignment: .center, spacing: 12) {
                if !dynamicTypeSize.isAccessibilitySize { rank }
                VStack(alignment: .leading, spacing: density.spacing(5)) {
                    if dynamicTypeSize.isAccessibilitySize { rank }
                    title.lineLimit(dynamicTypeSize.isAccessibilitySize || density == .spacious ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.properties["metrics"].text).channelText(14).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if let image = item.image, image.absoluteString != "https://zchengb-images.oss-cn-shenzhen.aliyuncs.com/1.jpeg", !dynamicTypeSize.isAccessibilitySize {
                    let side: CGFloat = density == .compact ? 48 : 60
                    Artwork(url: image).frame(width: side, height: side).clipShape(.rect(cornerRadius: 4))
                }
            }
        }
    }
    private func articleLayout<Content: View>(coverFirst: Bool = true, spacing: CGFloat = 14,
                                            @ViewBuilder content: () -> Content) -> some View {
        let layout = source == nil ? AnyLayout(HStackLayout(alignment: .center, spacing: spacing)) :
            AnyLayout(OverviewArticleLayout(coverFirst: coverFirst, spacing: spacing, coverTopInset: overviewCoverTopInset,
                                            coverWidth: overviewCoverWidth))
        return layout { content() }
    }
    private var krMetadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { krAuthor; krTime }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 4) { krAuthor; krTime }
            }
        }.channelText(11, lineHeight: 16).foregroundStyle(.secondary)
            .accessibilityElement(children: .combine).accessibilityIdentifier("36kr-metadata-\(item.index)")
    }
    private var krAuthor: some View { Label(item.properties["author"].text, systemImage: "person") }
    private var krTime: some View { Label(publicationTime(item.properties.first("publishDate", "publishTime")), systemImage: "clock").monospacedDigit() }
    @ViewBuilder private var rssContent: some View {
        switch rssStyle {
        case .list:
            HStack(alignment: .firstTextBaseline, spacing: density == .compact ? 8 : 10) {
                Circle().fill(.orange).frame(width: 6, height: 6).accessibilityHidden(true)
                title.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(item.title)
                Text(rssPublicationText(item.publicationDate, showsTime: rssShowsTime))
                    .channelText(12).monospacedDigit().foregroundStyle(.secondary).fixedSize().layoutPriority(1)
            }.frame(minHeight: 44)
        case .headline(let rank):
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(String(rank)).channelText(14, weight: .medium).monospacedDigit()
                    .foregroundStyle(rssRankColor(rank)).frame(width: rankDiameter + 6)
                title.lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(item.title)
            }
        case .article(let thumbnail):
            articleLayout {
                articleThumbnail(width: 140, height: 140 / 1.5, cornerRadius: 10) {
                    Artwork(url: thumbnail, symbol: "photo", showsLoadingSkeleton: true)
                }
                articleCopy {
                    VStack(alignment: .leading, spacing: density.spacing(6)) {
                        title.lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if let date = item.publicationDate {
                            Text(rssPublicationText(date, showsTime: false))
                                .channelText(12).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        }
    }
    private func rssRankColor(_ rank: Int) -> Color {
        switch rank {
        case 1: Color(red: 0.76, green: 0.39, blue: 0.37)
        case 2: Color(red: 0.69, green: 0.54, blue: 0.26)
        case 3: Color(red: 0.40, green: 0.53, blue: 0.57)
        default: .secondary
        }
    }
    @ViewBuilder private var movieRating: some View {
        if item.ratingStars.isEmpty {
            Text("暂无评分").channelText(14).foregroundStyle(.secondary)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { movieStars; Text(item.raw["rate"].text).channelText(14) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: density.spacing(6)) { movieStars; Text(item.raw["rate"].text).channelText(14) }
            }.foregroundStyle(.secondary).accessibilityElement(children: .ignore)
                .accessibilityLabel("评分 \(item.raw["rate"].text) 分，满分 10 分").accessibilityIdentifier("doubanMovie-rating-\(item.index)")
        }
    }
    private var movieStars: some View {
        HStack(spacing: 1) {
            ForEach(Array(item.ratingStars.enumerated()), id: \.offset) { _, symbol in
                Image(systemName: symbol).foregroundStyle(symbol == "star" ? Color.secondary.opacity(0.25) : movieStarColor(item.raw["rate"].number))
            }
        }.channelText(16).accessibilityHidden(true)
    }
    @ViewBuilder private var sinaHeat: some View {
        let count = compactCount(item.properties["viewers"].number)
        Text(count).channelText(dynamicTypeSize.isAccessibilitySize ? 12 : 13,
                               weight: dynamicTypeSize.isAccessibilitySize ? .regular : .medium)
            .monospacedDigit().foregroundStyle(.secondary)
            .accessibilityLabel("热度，\(count)").accessibilityIdentifier("sina-heat-\(item.index)")
    }
    @ViewBuilder private var editorialMetadata: some View {
        if channel == "sspai" {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { publishDate; Spacer(minLength: 12); editorialCounts }
                VStack(alignment: .leading, spacing: density.spacing(6)) { publishDate; editorialCounts }
            }.channelText(12).monospacedDigit().foregroundStyle(.secondary)
                .accessibilityElement(children: .combine).accessibilityIdentifier("sspai-metadata-\(item.index)")
        } else {
            VStack(alignment: .leading, spacing: density.spacing(6)) {
                Label(item.properties["owner"].text, systemImage: "person").channelText(12).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { videoViews; videoLikes }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 4) { videoViews; videoLikes }
                }.channelText(12)
            }.foregroundStyle(.secondary)
                .accessibilityElement(children: .combine).accessibilityIdentifier("bilibili-metadata-\(item.index)")
        }
    }
    private var videoViews: some View { Label(compactCount(item.properties["view"].number), systemImage: "play").accessibilityLabel("播放 \(compactCount(item.properties["view"].number))") }
    private var videoLikes: some View { Label(compactCount(item.properties["like"].number), systemImage: "hand.thumbsup").accessibilityLabel("点赞 \(compactCount(item.properties["like"].number))") }
    private var publishDate: some View { Text(item.raw["publishDate"].text).fixedSize() }
    private var editorialCounts: some View {
        HStack(spacing: 12) {
            Label(item.raw["likeCount"].text, systemImage: "bolt")
                .accessibilityLabel("点赞 \(item.raw["likeCount"].text)")
            Label(item.raw["commentCount"].text, systemImage: "bubble.right")
                .accessibilityLabel("评论 \(item.raw["commentCount"].text)")
        }.fixedSize(horizontal: true, vertical: false)
    }
    @ViewBuilder private var rank: some View {
        let top = (Int(item.rank) ?? 99) <= 3
        let colors = [["sina", "zhihu"].contains(channel) ? Color(red: 0.87, green: 0.28, blue: 0.29) : Color(red: 0.90, green: 0.47, blue: 0), Color(red: 0.96, green: 0.62, blue: 0), Color(red: 0.98, green: 0.77, blue: 0.1)]
        let color = colors[max(0, min(2, (Int(item.rank) ?? 1) - 1))]
        if channel == "sina" || isOverview && channel == "zhihu" {
            let position = Int(item.rank) ?? item.index + 1
            let featured = (1...3).contains(position)
            Text(String(position))
                .channelText(16, weight: featured ? .semibold : .regular).monospacedDigit()
                .foregroundStyle(featured ? colors[position - 1] : .secondary)
                .frame(width: rankDiameter + 6)
                .accessibilityLabel("第 \(position) 名").accessibilityIdentifier("\(channel)-rank-\(item.index)")
        } else if channel == "zhihu" {
            Text(String(format: "%02d", Int(item.rank) ?? item.index + 1))
                .channelText(16, weight: .bold)
                .monospacedDigit().foregroundStyle(top ? color : .secondary)
                .accessibilityIdentifier("zhihu-rank-\(item.index)")
        } else {
            Text(item.rank).channelText(12)
                .foregroundStyle(top ? Color.white : Color.secondary)
                .frame(width: rankDiameter * 18 / 22, height: rankDiameter * 18 / 22)
                .background(top ? color : Color.secondary.opacity(0.12), in: Circle())
        }
    }
}

struct TiobeRow: View {
    let item: NewsItem?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.map { "\($0.rank)  \($0.title)" } ?? "编程语言排行").channelText(16, weight: .medium)
                if let item {
                    Text("去年排名 \(item.properties["rankOfMonthLastYear"].text)")
                    Text("占比 \(item.properties["ratings"].text)")
                    Text("变化 \(item.properties["change"].text)").foregroundStyle(item.properties["isUp"].flag ? Color.green : .red)
                }
            }.channelText(14).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 6) {
                Text(item?.rank ?? monthLabel(yearOffset: 0)).frame(width: 44)
                Text(item?.properties["rankOfMonthLastYear"].text ?? monthLabel(yearOffset: -1)).frame(width: 44)
                Text(item?.title ?? "语言").channelText(14, weight: .medium).lineLimit(2).frame(maxWidth: .infinity)
                Text(item?.properties["ratings"].text ?? "占比").frame(width: 64)
                Text(item?.properties["change"].text ?? "变化").frame(width: 64)
                    .foregroundStyle(item.map { $0.properties["isUp"].flag ? Color.green : .red } ?? .secondary)
            }.channelText(14).monospacedDigit().foregroundStyle(item == nil ? Color.secondary : .primary)
        }
    }
    private func monthLabel(yearOffset: Int) -> String {
        let date = Calendar.current.date(byAdding: .year, value: yearOffset, to: .now) ?? .now
        return date.formatted(.dateTime.month(.abbreviated).year().locale(Locale(identifier: "en_US"))).replacingOccurrences(of: " ", with: "\n")
    }
}

struct ArenaRow: View {
    let item: NewsItem
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var vendor: String {
        let key = (item.properties["section"].text == "lab" ? item.title : item.properties["vendor"].text).lowercased().replacingOccurrences(of: " ", with: "")
        return ["spacexai": "xai", "z.ai": "zai", "zhipu": "zai", "thinkingmachines": "thinky"][key] ?? key
    }
    private var vendorName: String {
        ["alibaba": "Alibaba", "anthropic": "Anthropic", "deepseek": "DeepSeek", "google": "Google", "meta": "Meta", "minimax": "MiniMax", "moonshot": "Moonshot", "nvidia": "Nvidia", "openai": "OpenAI", "tencent": "Tencent", "thinky": "Thinky", "xai": "SpaceXAI", "xiaomi": "Xiaomi", "zai": "Z.ai"][vendor]
            ?? (item.properties["section"].text == "lab" ? item.title : item.properties["vendor"].text.capitalized)
    }
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(spacing: 4) {
                let position = Int(item.rank) ?? 99
                let colors = [Color(red: 230 / 255, green: 119 / 255, blue: 0), Color(red: 245 / 255, green: 159 / 255, blue: 0), Color(red: 252 / 255, green: 196 / 255, blue: 25 / 255)]
                Text(item.rank).channelText(15, weight: .bold, lineHeight: 16).monospacedDigit()
                    .foregroundStyle((1...3).contains(position) ? colors[position - 1] : .primary)
                let delta = Int(item.properties["delta"].number)
                Text(delta == 0 ? "—" : "\(delta > 0 ? "▲" : "▼")\(abs(delta))")
                    .channelText(9, weight: .semibold, lineHeight: 11).foregroundStyle(delta == 0 ? Color.secondary : delta < 0 ? .red : .green)
            }.frame(minWidth: 26)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) { identity; ArenaMetrics(item: item) }
            } else {
                identity.frame(maxWidth: .infinity, alignment: .leading)
                ArenaMetrics(item: item).frame(width: 118)
            }
        }
    }
    private var identity: some View {
        HStack(spacing: 10) {
            Group {
                // ponytail: bundled original SVGs; new/unavailable vendors use initials until an asset is added.
                if UIImage(named: "arena-\(vendor)") != nil {
                    Image("arena-\(vendor)").resizable().scaledToFit().foregroundStyle(.primary)
                } else {
                    Text(String(vendorName.prefix(1))).channelText(12, weight: .semibold).frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary, in: .rect(cornerRadius: 5))
                }
            }.frame(width: 22, height: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.properties["section"].text == "lab" ? vendorName : item.title).channelText(13, weight: .semibold, lineHeight: 16)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2).fixedSize(horizontal: false, vertical: true)
                Text(item.properties["section"].text == "lab" ? item.properties["bestModel"].text : vendorName)
                    .channelText(10, lineHeight: 13).foregroundStyle(.secondary).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct ArenaMetrics: View {
    let item: NewsItem
    @Environment(\.colorScheme) private var colorScheme
    private let metrics = [("score", "Net"), ("confirmedSuccess", "Success"), ("praiseComplaint", "Praise"), ("steerability", "Steer")]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), alignment: .leading, spacing: 8) { cells }
    }
    @ViewBuilder private var cells: some View {
        ForEach(metrics, id: \.0) { key, title in
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased()).channelText(8, lineHeight: 10).underline().foregroundStyle(.secondary)
                Text(item.properties[key] == .null ? "—" : String(format: "%.1f%%", item.properties[key].number * 100) + (item.properties[key].number > 0 ? " ▲" : item.properties[key].number < 0 ? " ▼" : ""))
                    .channelText(11, weight: .semibold, lineHeight: 14).monospacedDigit()
                    .foregroundStyle(item.properties[key] == .null || item.properties[key].number == 0 ? Color.secondary : item.properties[key].number < 0
                        ? (colorScheme == .dark ? .red : Color(red: 0.70, green: 0.17, blue: 0.16))
                        : (colorScheme == .dark ? .green : Color(red: 0.15, green: 0.43, blue: 0.23)))
            }.frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        }
    }
}

final class FeedScrollController: ObservableObject {
    weak var anchor: UIView?
    var visibleRSSItemID: String?
    @MainActor func scrollToTop(animated: Bool) -> Bool {
        guard let scrollView = stopScrolling() else { return false }
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: -scrollView.adjustedContentInset.top), animated: animated)
        return true
    }

    @discardableResult @MainActor func stopScrolling() -> UIScrollView? {
        var ancestor = anchor?.superview
        while let view = ancestor {
            if let scrollView = view as? UIScrollView {
                // Interrupt momentum before starting the return; SwiftUI's proxy can lose requests during deceleration.
                if #available(iOS 17.4, *) { scrollView.stopScrollingAndZooming() }
                else { scrollView.setContentOffset(scrollView.contentOffset, animated: false) }
                return scrollView
            }
            ancestor = view.superview
        }
        return nil
    }
}

private struct FeedScrollAnchor: UIViewRepresentable {
    let controller: FeedScrollController
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        controller.anchor = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { controller.anchor = view }
}

struct StockMap: View {
    @Environment(AppStore.self) private var store
    let items: [NewsItem]
    var height: CGFloat?
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        GeometryReader { geometry in
            let gap = store.feedDensity.spacing(3)
            let rects = stockRects(items, in: CGRect(origin: .zero, size: geometry.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let rect = rects[index]
                    let change = item.raw["value"].array.last?.text ?? "0"
                    let value = Double(change) ?? 0
                    NavigationLink(value: item) {
                        VStack(spacing: store.feedDensity.spacing(4)) {
                            Text(item.title).channelText(12, weight: .medium, lineHeight: 14).lineLimit(1)
                            Text(change + "%").channelText(12, lineHeight: 14).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(stockChangeColor(value, colorScheme: colorScheme))
                        }.frame(width: max(0, rect.width - gap), height: max(0, rect.height - gap))
                            .background(stockBackground(value, colorScheme: colorScheme), in: .rect(cornerRadius: 2)).clipped()
                    }.buttonStyle(.plain).offset(x: rect.minX, y: rect.minY)
                        .accessibilityIdentifier("stock-sector-\(item.index)")
                }
            }
        }.frame(height: height).accessibilityLabel("沪深板块热力图，面积代表市值，红涨绿跌")
    }
}

func movieStarColor(_ rate: Double) -> Color {
    // Extension's five-star thresholds 2 / 4 correspond to scores 4 / 8.
    if rate <= 4 { return Color(red: 153.0 / 255, green: 169.0 / 255, blue: 191.0 / 255) }
    if rate < 8 { return Color(red: 247.0 / 255, green: 186.0 / 255, blue: 42.0 / 255) }
    return Color(red: 1, green: 153.0 / 255, blue: 0)
}

func stockBackground(_ change: Double, colorScheme: ColorScheme = .light) -> Color {
    let rgb: (Double, Double, Double)
    switch change {
    case ..<(-3): rgb = colorScheme == .dark ? (44, 93, 73) : (206, 234, 219)
    case ..<(-1): rgb = colorScheme == .dark ? (33, 68, 57) : (226, 242, 233)
    case ..<0: rgb = colorScheme == .dark ? (29, 49, 44) : (240, 249, 244)
    case 0: rgb = colorScheme == .dark ? (43, 45, 49) : (225, 229, 233)
    case ...1: rgb = colorScheme == .dark ? (54, 33, 39) : (255, 240, 242)
    case ...3: rgb = colorScheme == .dark ? (77, 40, 47) : (255, 228, 230)
    default: rgb = colorScheme == .dark ? (109, 50, 60) : (254, 208, 213)
    }
    return Color(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255)
}

func stockChangeColor(_ change: Double, colorScheme: ColorScheme) -> Color {
    if change == 0 { return Color(white: colorScheme == .dark ? 0.70 : 0.38) }
    if change < 0 { return colorScheme == .dark ? Color(red: 0.49, green: 0.88, blue: 0.69) : Color(red: 0.15, green: 0.43, blue: 0.23) }
    return colorScheme == .dark ? Color(red: 1, green: 0.60, blue: 0.58) : Color(red: 0.70, green: 0.17, blue: 0.16)
}

func stockRects(_ items: [NewsItem], in bounds: CGRect) -> [CGRect] {
    guard items.count > 1 else { return items.isEmpty ? [] : [bounds] }
    let weights = items.map { max(1, $0.raw["value"].array.first?.number ?? 1) }
    let total = weights.reduce(0, +)
    var split = 1, sum = weights[0]
    while split < items.count - 1 && sum < total / 2 { sum += weights[split]; split += 1 }
    let fraction = sum / total
    let horizontal = bounds.width > bounds.height
    let a = CGRect(x: bounds.minX, y: bounds.minY, width: horizontal ? bounds.width * fraction : bounds.width, height: horizontal ? bounds.height : bounds.height * fraction)
    let b = CGRect(x: horizontal ? a.maxX : bounds.minX, y: horizontal ? bounds.minY : a.maxY, width: horizontal ? bounds.width - a.width : bounds.width, height: horizontal ? bounds.height : bounds.height - a.height)
    return stockRects(Array(items[..<split]), in: a) + stockRects(Array(items[split...]), in: b)
}
