import SwiftUI

enum FeedDensity: String, CaseIterable, Identifiable {
    case compact, standard, spacious
    var id: String { rawValue }
    var title: String {
        switch self { case .compact: return "紧凑"; case .standard: return "标准"; case .spacious: return "舒展" }
    }

    // Scale the space between items separately from type and minimum touch targets.
    func spacing(_ standard: CGFloat) -> CGFloat {
        self == .compact ? (standard * 0.6).rounded() : standard
    }
}

@MainActor @Observable final class AppStore {
    var channels: [Channel] = []
    var news: JSON = .object([:]) {
        didSet { newsItems.removeAll(keepingCapacity: true) }
    }
    private(set) var codexRadar: CodexRadar?
    private(set) var analysis = AnalysisBenchmark(charts: [])
    var rss: JSON = .object([:]) {
        didSet { rssItems.removeAll(keepingCapacity: true) }
    }
    @ObservationIgnored private var newsItems: [String: [NewsItem]] = [:]
    @ObservationIgnored private var rssItems: [String: [NewsItem]] = [:]
    var loading = false
    var channelErrors: [String: String] = [:]
    private(set) var failedGithubPeriods = Set<GithubPeriod>()
    private(set) var catalogFailed = false
    private var failedRSS = Set<String>()
    @ObservationIgnored private var rssRequestID = 0
    var error: String?
    var message: String?
    var update: JSON?
    var availableUpdate: JSON?
    var email = UserDefaults.standard.string(forKey: "native.email") ?? ""
    var userInfo: JSON?
    var loggedIn: Bool { Credential.shared.isLoggedIn }
    var selectedChannel = UserDefaults.standard.string(forKey: "native.selectedChannel") ?? "sina" {
        didSet {
            if selectedChannel != oldValue { UserDefaults.standard.set(selectedChannel, forKey: "native.selectedChannel") }
        }
    }
    var appearance = UserDefaults.standard.string(forKey: "native.appearance") ?? "system" {
        didSet { UserDefaults.standard.set(appearance, forKey: "native.appearance") }
    }
    var readingSize = UserDefaults.standard.string(forKey: "native.readingSize") ?? "system" {
        didSet { UserDefaults.standard.set(readingSize, forKey: "native.readingSize") }
    }
    var readingScale: CGFloat { readingSize == "small" ? 0.9 : readingSize == "large" ? 1.2 : 1 }
    var feedDensity: FeedDensity { readingSize == "small" ? .compact : .standard }
    let overview: OverviewPreferences
    var syncEnabled = UserDefaults.standard.bool(forKey: "native.syncEnabled") {
        didSet {
            UserDefaults.standard.set(syncEnabled, forKey: "native.syncEnabled")
            syncOverview()
        }
    }
    var lastSync = UserDefaults.standard.string(forKey: "native.lastSync") ?? "尚未同步"
    let api: API
    let polymarket: PolymarketFeed
    let metals = MetalsFeed()
    let overviewMarkets = OverviewMarkets()
    private let cacheURL = URL.applicationSupportDirectory.appendingPathComponent("InfoHub/news.json")
    private var syncTask: Task<Void, Never>?
    private var profileTask: Task<Void, Never>?
    var enabledChannels: [Channel] { channels.filter { $0.enabled && $0.supported } }
    var current: Channel? { enabledChannels.first { $0.id == selectedChannel } ?? enabledChannels.first }
    var colorScheme: ColorScheme? { appearance == "system" ? nil : appearance == "dark" ? .dark : .light }

    init(api: API = API(), overviewDefaults: UserDefaults = .standard) {
        self.api = api
        polymarket = PolymarketFeed(api: api)
        overview = OverviewPreferences(defaults: overviewDefaults)
        #if DEBUG
        if Self.usesErrorFixture {
            channels = Self.errorFixtureChannels
            return
        }
        #endif
        if let data = UserDefaults.standard.data(forKey: "native.channels"), let raw = try? JSONDecoder().decode([JSON].self, from: data) { channels = raw.map(Channel.init) }
        if let data = try? Data(contentsOf: cacheURL), let cached = try? JSONDecoder().decode(JSON.self, from: data) {
            news = cached["news"]; rss = cached["rss"]
            let cachedRadar = CodexRadar(payload: news[CodexRadar.code])
            if !cachedRadar.models.isEmpty { codexRadar = cachedRadar }
            analysis = AnalysisBenchmark(charts: AnalysisChart.charts(in: news["artificialAnalysis"]))
        }
        if !channels.isEmpty { channels = Channel.mobileCatalog(existing: channels, remote: []) }
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS"] == "feed" {
            let run = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS_RUN"] ?? "default"
            for suffix in ["a", "b"] where !channels.contains(where: { $0.id == "fixture-\(run)-feed-\(suffix)" }) {
                channels.append(Channel(.object(["id": .string("fixture-\(run)-feed-\(suffix)"), "title": .string("测试资讯 \(suffix)"),
                    "isRss": .bool(true), "enable": .bool(true), "rssUrl": .string("https://example.org/\(run)/\(suffix).xml")])))
            }
        }
        #endif
    }
    func start() async {
        if loggedIn { refreshUserInfo() }
        await refresh(loadCatalog: true)
        await checkUpdate(silent: true)
    }

    private func refreshCatalog() async {
        do {
            let defaults = try await api.request("news-channels/default", query: [
                URLQueryItem(name: "supportsPolymarket", value: "true"),
                URLQueryItem(name: "supportsPreciousMetals", value: "true")
            ]).array.map(Channel.init)
            guard !Task.isCancelled else { return }
            catalogFailed = false
            channels = Channel.mobileCatalog(existing: channels, remote: defaults)
            #if DEBUG
            if Self.usesErrorFixture { return }
            #endif
            persistChannels()
        } catch {
            guard !Task.isCancelled else { return }
            channels = Channel.mobileCatalog(existing: channels, remote: [])
            catalogFailed = true
        }
    }
    func refreshOverview(settings: OverviewSettings? = nil) async {
        let sources = (settings ?? overviewSettings).marketPreviews(in: channels)
        async let markets: Void = overviewMarkets.load(sources, using: api, refresh: true)
        await refresh()
        await markets
    }

    func refresh(loadCatalog: Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        if loadCatalog || catalogFailed { await refreshCatalog() }
        guard !Task.isCancelled else { return }
        async let normal = fetchNews("normal-news", query: [URLQueryItem(name: "omitFailedChannels", value: "true")])
        async let github = fetchNews("news/github")
        async let analysis = fetchNews("news/artificial-analysis")
        let hasApplePodcasts = channels.contains { !$0.isRSS && $0.code == ApplePodcasts.code }
        async let podcasts: Result<JSON, Error>? = hasApplePodcasts ? fetchNews(ApplePodcasts.path) : nil
        let hasCodexRadar = channels.contains { !$0.isRSS && $0.code == CodexRadar.code }
        async let radar: Result<JSON, Error>? = hasCodexRadar ? fetchNews(CodexRadar.path) : nil
        let results = await (normal, github, analysis)
        guard !Task.isCancelled else { return }
        applyNormalNewsResult(results.0)
        applyChannelResult(results.1, code: "github")
        applyChannelResult(results.2, code: "artificialAnalysis")
        if let podcastResult = await podcasts, !Task.isCancelled { applyChannelResult(podcastResult, code: ApplePodcasts.code) }
        if let radarResult = await radar, !Task.isCancelled { applyChannelResult(radarResult, code: CodexRadar.code) }
        guard !Task.isCancelled else { return }
        await refreshRSS()
        #if DEBUG
        if Self.usesErrorFixture { return }
        #endif
        do {
            try await Self.writeCache(.object(["news": news, "rss": rss]), to: cacheURL)
        } catch { self.error = error.localizedDescription }
    }
    private nonisolated static func writeCache(_ payload: JSON, to url: URL) async throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(payload).write(to: url, options: .atomic)
    }
    private func fetchNews(_ path: String, query: [URLQueryItem] = []) async -> Result<JSON, Error> {
        do { return .success(try await api.request(path, query: query)) } catch { return .failure(error) }
    }
    func hasFeedError(_ channel: Channel) -> Bool {
        if channel.isRSS {
            return failedRSS.contains(channel.rssURL) || rss[channel.rssURL]["error"].flag
        }
        return channelErrors[channel.code] != nil
    }

    private static func isFeedList(_ payload: JSON) -> Bool {
        guard case .array(let items) = payload else { return false }
        // An empty list is a valid response. A list of invalid rows is not.
        return items.allSatisfy { !$0.object.isEmpty }
    }

    func applyNormalNewsResult(_ result: Result<JSON, Error>) {
        // The batch endpoint does not own the individually fetched boards.
        let codes = Channel.codes.subtracting(["featured", "github", "artificialAnalysis",
            ApplePodcasts.code, CodexRadar.code, Polymarket.code, PreciousMetals.code])
        let payload = try? result.get()
        var updated = news.object
        for code in codes {
            guard let value = payload?[code], Self.isFeedList(value) else {
                channelErrors[code] = "频道暂时不可用"
                continue
            }
            updated[code] = value
            channelErrors[code] = nil
        }
        news = .object(updated)
    }

    func applyChannelResult(_ result: Result<JSON, Error>, code: String) {
        do {
            let payload = try result.get()
            if code == "github" {
                var valid = false
                for period in GithubPeriod.allCases {
                    if !period.items(in: payload).isEmpty {
                        news[code][period.rawValue] = payload[period.rawValue]; valid = true
                    } else if news[code][period.rawValue] == .null { news[code][period.rawValue] = payload[period.rawValue] }
                }
                guard valid else { throw APIError.message("GitHub 榜单暂时不可用，下拉重试") }
                let failed = GithubPeriod.allCases.filter { $0.items(in: payload).isEmpty }
                failedGithubPeriods = Set(failed)
                channelErrors[code] = failed.isEmpty ? nil : failed.map(\.title).joined(separator: "、") + "更新失败，保留上次内容"
            } else if code == ApplePodcasts.code {
                guard !ApplePodcasts.episodes(in: payload).isEmpty else {
                    throw APIError.message("Apple Podcasts 榜单暂时不可用")
                }
                news[code] = payload; channelErrors[code] = nil
            } else if code == CodexRadar.code {
                let benchmark = CodexRadar(payload: payload)
                guard !benchmark.models.isEmpty else { throw APIError.message("Codex Radar 榜单暂时不可用") }
                codexRadar = benchmark
                news[code] = payload; channelErrors[code] = nil
            } else {
                let charts = AnalysisChart.charts(in: payload)
                let benchmark = AnalysisBenchmark(charts: charts)
                guard !benchmark.models.isEmpty else { throw APIError.message("AI Analysis 榜单暂时不可用") }
                analysis = benchmark
                news[code] = payload; channelErrors[code] = nil
            }
        } catch {
            if code == "github" { failedGithubPeriods = Set(GithubPeriod.allCases) }
            channelErrors[code] = error.localizedDescription
        }
    }

    func refreshRSS() async {
        rssRequestID += 1
        let requestID = rssRequestID
        let urls = enabledChannels.filter(\.isRSS).map(\.rssURL)
        guard !urls.isEmpty else { failedRSS.removeAll(); return }
        let response: JSON?
        do {
            response = try await api.request("rss-news", body: .object(["rssUrls": .array(urls.map(JSON.string))]))
        } catch { response = nil }
        guard requestID == rssRequestID, !Task.isCancelled else { return }
        applyRSSResponse(response, requested: Set(urls))
    }

    func applyRSSResponse(_ response: JSON?, requested: Set<String>) {
        // A missing feed or an explicit provider error must not overwrite saved articles.
        var failures = requested
        var updated = rss.object
        for feed in response?.array ?? [] {
            let url = feed["rssUrl"].text
            guard requested.contains(url), !feed["error"].flag, Self.isFeedList(feed["items"]) else { continue }
            updated[url] = feed
            failures.remove(url)
        }
        failedRSS = failures
        rss = .object(updated)
    }
    func items(for channel: Channel) -> [NewsItem] {
        // Read the observable payload even on a hit, so mounted feeds still react to refreshes.
        if channel.isRSS {
            let url = channel.rssURL
            let feed = rss[url]
            if let items = rssItems[url] { return items }
            let items = feed["items"].array.enumerated().map { NewsItem(raw: $0.element, index: $0.offset) }
            rssItems[url] = items
            return items
        }
        let code = channel.code
        let payload = news[code]
        if let items = newsItems[code] { return items }
        let items: [NewsItem]
        switch code {
        case "github": items = GithubPeriod.daily.items(in: payload)
        case ApplePodcasts.code: items = ApplePodcasts.episodes(in: payload)
        default: items = payload.array.enumerated().map { NewsItem(raw: $0.element, index: $0.offset) }
        }
        newsItems[code] = items
        return items
    }
    var overviewSettings: OverviewSettings {
        overview.saved ?? defaultOverviewSettings
    }
    var defaultOverviewSettings: OverviewSettings {
        var settings = OverviewSettings()
        settings.hiddenChannels = Set(channels.filter { !$0.isRSS && $0.availableInOverview && !$0.enabled }.map(\.id))
        return settings
    }
    func openOverviewSource(_ channel: Channel) {
        guard enabledChannels.contains(where: { $0.id == channel.id }) else {
            message = "请先在「订阅」中开启\(channel.title)"
            return
        }
        selectedChannel = channel.id
    }
    func syncOverview(keepLocalVersion: Int? = nil) {
        overview.sync(api: api, email: email, enabled: syncEnabled, keepLocalVersion: keepLocalVersion)
    }
    func persistChannels() {
        if let data = try? JSONEncoder().encode(channels.map(\.raw)) { UserDefaults.standard.set(data, forKey: "native.channels") }
        if !enabledChannels.contains(where: { $0.id == selectedChannel }), let first = enabledChannels.first { selectedChannel = first.id }
    }
    func channelsChanged() {
        persistChannels()
        Task { await refreshRSS() }
        if syncEnabled && loggedIn {
            syncTask?.cancel()
            syncTask = Task {
                do {
                    try await Task.sleep(for: .seconds(1))
                    try await sync(download: false, automatic: true)
                } catch is CancellationError { return }
                catch { self.error = error.localizedDescription }
            }
        }
    }
    func setChannelEnabled(_ enabled: Bool, id: String) {
        guard let index = channels.firstIndex(where: { $0.id == id }),
              channels[index].supported, channels[index].enabled != enabled else { return }
        channels[index].enabled = enabled
        channelsChanged()
    }
    func removeRSS(id: String) {
        guard let index = channels.firstIndex(where: { $0.id == id && $0.isRSS }) else { return }
        channels.remove(at: index)
        channelsChanged()
    }
    func subscribeRSS(_ recommendation: JSON) async throws {
        guard let url = webURL(recommendation["rssUrl"].text), !recommendation["title"].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw APIError.message("推荐来源的名称或订阅地址无效")
        }
        if let index = channels.firstIndex(where: { $0.isRSS && $0.rssURL == url.absoluteString }) {
            if !channels[index].enabled { channels[index].enabled = true; channelsChanged() }
            return
        }
        try await saveRSS(name: recommendation["title"].text, url: url.absoluteString, editing: nil, recommendation: recommendation)
    }
    func saveRSS(name: String, url: String, editing: Channel?, recommendation: JSON?) async throws {
        guard let parsed = webURL(url), !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw APIError.message("请输入名称和有效的 HTTP / HTTPS 订阅地址") }
        guard !channels.contains(where: { $0.isRSS && $0.rssURL == parsed.absoluteString && $0.id != editing?.id }) else { throw APIError.message("已订阅此 RSS") }
        var body = JSON.object(["rssUrl": .string(parsed.absoluteString)])
        if let recommendation, recommendation["id"] != .null { body["recommendationId"] = recommendation["id"] }
        let resource = try await api.request("rss-resource", body: body)
        // A second save or a restore may have changed subscriptions while the request was in flight.
        guard !channels.contains(where: { $0.isRSS && $0.rssURL == parsed.absoluteString && $0.id != editing?.id }) else { throw APIError.message("已订阅此 RSS") }
        var channel = editing ?? Channel(.object(["id": .string(UUID().uuidString), "isRss": .bool(true), "enable": .bool(true)]))
        channel.raw["title"] = .string(name); channel.raw["tabTitle"] = .string(name)
        channel.raw["rssUrl"] = .string(parsed.absoluteString)
        channel.raw["desc"] = resource["description"]; channel.raw["iconUrl"] = resource["iconUrl"]
        if let index = channels.firstIndex(where: { $0.id == channel.id }) { channels[index] = channel } else { channels.insert(channel, at: 0) }
        channelsChanged()
    }
    func signIn(email: String, code: String) async throws {
        let response = try await api.request("user/sign-in", body: .object(["email": .string(email), "verificationCode": .string(code)]))
        guard let token = response["accessToken"].text.nilIfEmpty else { throw APIError.message("服务器未返回登录凭证") }
        try Credential.shared.save(token)
        profileTask?.cancel(); userInfo = nil
        if self.email.caseInsensitiveCompare(email) != .orderedSame {
            syncTask?.cancel(); syncEnabled = false; lastSync = "尚未同步"
            UserDefaults.standard.removeObject(forKey: "native.syncVersion")
            UserDefaults.standard.removeObject(forKey: "native.lastSync")
        }
        self.email = email
        UserDefaults.standard.set(email, forKey: "native.email")
        overview.activate(email: email)
        refreshUserInfo()
    }
    func signOut() {
        syncTask?.cancel(); profileTask?.cancel()
        Credential.shared.clear()
        guard !loggedIn else { error = "无法安全删除登录凭证，请重试"; return }
        email = ""; userInfo = nil; syncEnabled = false; lastSync = "尚未同步"
        UserDefaults.standard.removeObject(forKey: "native.email")
        UserDefaults.standard.removeObject(forKey: "native.syncVersion")
        UserDefaults.standard.removeObject(forKey: "native.lastSync")
    }
    func refreshUserInfo(showError: Bool = true) {
        profileTask?.cancel()
        guard let token = Credential.shared.token else { userInfo = nil; return }
        profileTask = Task {
            do {
                let info = try await api.request("user/me", requiredToken: token)
                try requireCurrentSession(token)
                if let address = info["email"].text.nilIfEmpty {
                    email = address; UserDefaults.standard.set(address, forKey: "native.email")
                    overview.activate(email: address)
                    syncOverview()
                }
                userInfo = info
            } catch is CancellationError { return }
            catch {
                if showError, Credential.shared.token == token { self.error = error.localizedDescription }
            }
        }
    }
    func updateUserInfo(name: String, avatar: Data?, sessionToken: String?) async throws {
        guard let token = sessionToken else { throw APIError.message("请先登录") }
        let normalized = name.trimmingCharacters(in: CharacterSet(charactersIn: "\u{0}"..."\u{20}"))
        guard (2...30).contains(normalized.unicodeScalars.count) else {
            throw APIError.message("名字长度需为2-30个字符")
        }
        guard !normalized.unicodeScalars.contains(where: {
            (0...0x1F).contains($0.value) || (0x7F...0x9F).contains($0.value) || $0.value == 0x2028 || $0.value == 0x2029
        }) else { throw APIError.message("名字不能包含换行或控制字符") }
        try requireCurrentSession(token)
        profileTask?.cancel()
        let info = try await api.updateUserInfo(name: normalized, avatar: avatar, requiredToken: token)
        try requireCurrentSession(token)
        guard !info["name"].text.isEmpty, let address = info["email"].text.nilIfEmpty else {
            throw APIError.message("服务器返回的用户资料无效")
        }
        email = address
        UserDefaults.standard.set(address, forKey: "native.email")
        userInfo = info
    }
    func sync(download: Bool, automatic: Bool = false) async throws {
        guard let token = Credential.shared.token else { throw APIError.message("请先登录") }
        do {
            if automatic {
                let remote = try await api.request("user/news-channel-config/version", requiredToken: token)["version"].text
                try requireCurrentSession(token)
                let local = UserDefaults.standard.string(forKey: "native.syncVersion") ?? ""
                guard remote == local else {
                    syncEnabled = false
                    throw APIError.message("云端订阅已在其他设备更新。自动同步已暂停，请在「我的」选择恢复云端配置或上传本机配置。")
                }
            }
            if download {
                let result = try await api.request("user/news-channel-config", requiredToken: token)
                try requireCurrentSession(token)
                guard let content = result["content"].text.data(using: .utf8), !content.isEmpty else { throw APIError.message("云端还没有订阅配置，请先上传") }
                let restored = try JSONDecoder().decode([JSON].self, from: content).map(Channel.init)
                guard restored.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty }), Set(restored.map(\.id)).count == restored.count else {
                    throw APIError.message("云端订阅格式无效，本机配置未更改")
                }
                channels = Channel.mobileCatalog(existing: restored, remote: [])
                UserDefaults.standard.set(result["version"].text, forKey: "native.syncVersion")
                persistChannels()
                await refreshRSS()
            } else {
                let content = String(decoding: try JSONEncoder().encode(channels.map(\.raw)), as: UTF8.self)
                let result = try await api.request("user/news-channel-config", body: .object(["content": .string(content)]), requiredToken: token)
                try requireCurrentSession(token)
                UserDefaults.standard.set(result["newVersion"].text, forKey: "native.syncVersion")
            }
            try requireCurrentSession(token)
            lastSync = Date.now.formatted(date: .abbreviated, time: .shortened)
            UserDefaults.standard.set(lastSync, forKey: "native.lastSync")
        } catch {
            if let current = Credential.shared.token, current != token { throw CancellationError() }
            throw error
        }
    }
    private func requireCurrentSession(_ token: String) throws {
        guard !Task.isCancelled, Credential.shared.token == token else { throw CancellationError() }
    }
    func checkUpdate(silent: Bool = false) async {
        do {
            #if DEBUG
            // Explicit UI-test metadata only; never changes the server or opens an update link.
            if let mode = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_UPDATE"],
               mode == "available" || mode == "required" {
                try applyUpdateInfo(.object(["latestVersion": .string("9999.0"), "latestVersionCode": .number(9999),
                                            "isMandatory": .bool(mode == "required"), "updateMessage": .string("版本更新测试"),
                                            "updateUrl": .string("https://infohub.net.cn/")]), silent: silent)
                return
            }
            #endif
            try applyUpdateInfo(await api.request("app/versions")["versions"]["ios"], silent: silent)
        } catch { if !silent { self.error = error.localizedDescription } }
    }
    func applyUpdateInfo(_ result: JSON, silent: Bool) throws {
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        guard !result["latestVersion"].text.isEmpty else { throw APIError.message("暂无 iOS 版本信息") }
        let newer = result["latestVersion"].text.compare(current, options: .numeric) == .orderedDescending
            || (result["latestVersion"].text == current && result["latestVersionCode"].number > (Double(build) ?? 0))
        availableUpdate = newer ? result : nil
        update = availableUpdate
        if !newer && !silent { message = "已是最新版本" }
    }
}

// Overview uses intraday quotes and all categories independently of the open tabs' filters.
@MainActor @Observable final class OverviewMarkets {
    private(set) var quotes: [PreciousMetals.LatestQuote]?
    private(set) var events: [Polymarket.Event]?
    private(set) var failures = Set<String>()
    private var requests = [String: UUID]()

    func failedWithoutPreview(_ code: String) -> Bool {
        guard failures.contains(code) else { return false }
        return (code == PreciousMetals.code && quotes == nil) || (code == Polymarket.code && events == nil)
    }

    func load(_ sources: Set<String>, using api: API, refresh: Bool = false) async {
        guard !sources.isEmpty else { return }
        await withTaskGroup(of: Void.self) { group in
            if sources.contains(PreciousMetals.code), refresh || quotes == nil || failures.contains(PreciousMetals.code) {
                group.addTask { await self.fetch(PreciousMetals.code, using: api) }
            }
            if sources.contains(Polymarket.code), refresh || events == nil || failures.contains(Polymarket.code) {
                group.addTask { await self.fetch(Polymarket.code, using: api) }
            }
        }
    }

    private func fetch(_ code: String, using api: API) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        requests[code] = id
        failures.remove(code)
        do {
            if code == PreciousMetals.code {
                let prices = try await api.metalPrices(for: .day)
                guard let day = prices[.day] else { throw APIError.message("暂无金银报价") }
                guard requests[code] == id, !Task.isCancelled else { return }
                quotes = day.latestQuotes
            } else {
                let page = try await api.polymarketPage(category: .all, cursor: nil)
                guard requests[code] == id, !Task.isCancelled else { return }
                var seen = Set<String>()
                events = Array(page.events.filter { seen.insert($0.id).inserted }.prefix(3))
            }
        } catch {
            guard requests[code] == id, !Task.isCancelled else { return }
            failures.insert(code)
        }
    }
}


#if DEBUG
private extension AppStore {
    static let usesErrorFixture = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS"] == "channel-error"
    static var errorFixtureChannels: [Channel] {
        let tabs = [("featured", "总览"), ("zhihu", "知乎"), ("sspai", "少数派"),
                    ("36kr", "36 氪"), ("nnGroup", "NN/g"), ("history", "历史上的今天"),
                    ("arena", "Arena"), ("tiobe", "TIOBE"), ("github", "GitHub"),
                    ("artificialAnalysis", "AI Analysis"), ("codexRadar", "Codex Radar"),
                    ("stock", "实时沪深"), ("polymarket", "Polymarket"), ("preciousMetals", "金银走势"),
                    ("applePodcasts", "Apple Podcasts"), ("xiaoyuzhou", "小宇宙 FM"),
                    ("bilibili", "哔哩哔哩"), ("doubanMovie", "豆瓣电影"), ("sina", "微博")]
        var channels = tabs.map { code, title in
            Channel(.object(["channelCode": .string(code), "title": .string(title), "enable": .bool(true)]))
        }
        channels.insert(Channel(.object(["id": .string("fixture-rss"), "title": .string("RSS"),
            "isRss": .bool(true), "enable": .bool(true), "rssUrl": .string("https://example.org/fixture.xml")])), at: 1)
        return channels
    }
}
#endif
