import XCTest
import SwiftUI
import UIKit
import ImageIO
import Observation
@testable import InfoHub

final class ContractTests: XCTestCase {
    @MainActor func testProfileUpdatesValidateAndRespectCurrentAccount() async throws {
        setenv("INFOHUB_TEST_FAKE_CREDENTIALS", "1", 1)
        let defaults = UserDefaults.standard
        let originalEmail = defaults.object(forKey: "native.email")
        let originalToken = Credential.shared.token
        defer {
            Credential.shared.clear()
            if let originalToken { try? Credential.shared.save(originalToken) }
            if let originalEmail { defaults.set(originalEmail, forKey: "native.email") }
            else { defaults.removeObject(forKey: "native.email") }
            ProfileFixtureProtocol.handler = nil
            unsetenv("INFOHUB_TEST_FAKE_CREDENTIALS")
        }
        try Credential.shared.save("fixture-a")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProfileFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let store = AppStore(api: API(baseURL: URL(string: "https://profile.invalid/api")!, session: session))
        store.userInfo = .object(["name": .string("Before"), "email": .string("a@example.invalid")])

        let lock = NSLock()
        var requests: [URLRequest] = []
        let response = #"{"name":"Updated","email":"a@example.invalid","avatar":"https://example.invalid/avatar.png"}"#
        var delayed: XCTestExpectation?
        ProfileFixtureProtocol.handler = { request in
            lock.lock(); requests.append(request); lock.unlock()
            let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            if text.contains("Delayed") { delayed?.fulfill(); return (200, response, 0.3) }
            if text.contains("Failure") { return (500, #"{"message":"测试保存失败"}"#, 0) }
            return (200, response, 0)
        }
        for invalid in ["A", String(repeating: "a", count: 31), "a\nb", "a\u{2028}b", "Alice\u{2028}"] {
            do { try await store.updateUserInfo(name: invalid, avatar: nil, sessionToken: "fixture-a"); XCTFail("Expected invalid name") }
            catch { XCTAssertEqual(store.userInfo?["name"].text, "Before") }
        }
        XCTAssertTrue(requests.isEmpty, "Invalid names must not reach the network")

        try await store.updateUserInfo(name: "  新名字  ", avatar: nil, sessionToken: "fixture-a")
        XCTAssertEqual(store.userInfo?["name"].text, "Updated")
        let nameRequest = try XCTUnwrap(requests.last)
        XCTAssertEqual(nameRequest.url?.path, "/api/user/me")
        XCTAssertEqual(nameRequest.httpMethod, "PATCH")
        XCTAssertEqual(nameRequest.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-a")
        let contentType = try XCTUnwrap(nameRequest.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))
        let boundary = String(contentType.dropFirst("multipart/form-data; boundary=".count))
        let nameBody = String(decoding: try XCTUnwrap(nameRequest.httpBody), as: UTF8.self)
        XCTAssertTrue(nameBody.contains("name=\"name\"\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n新名字\r\n"))
        XCTAssertFalse(nameBody.contains("name=\"avatar\""))
        XCTAssertTrue(nameBody.hasSuffix("--\(boundary)--\r\n"))

        let avatar = Data([137, 80, 78, 71, 0, 255])
        try await store.updateUserInfo(name: "👩‍💻 User", avatar: avatar, sessionToken: "fixture-a")
        let avatarBody = try XCTUnwrap(requests.last?.httpBody)
        XCTAssertNotNil(avatarBody.range(of: Data("name=\"avatar\"; filename=\"avatar.png\"\r\nContent-Type: image/png\r\n\r\n".utf8)))
        XCTAssertNotNil(avatarBody.range(of: avatar))

        do { try await store.updateUserInfo(name: "Failure", avatar: nil, sessionToken: "fixture-a"); XCTFail("Expected error") }
        catch { XCTAssertEqual(store.userInfo?["name"].text, "Updated") }
        let started = expectation(description: "Old account update started")
        delayed = started
        let oldAccount = Task { try await store.updateUserInfo(name: "Delayed", avatar: nil, sessionToken: "fixture-a") }
        await fulfillment(of: [started], timeout: 2)
        try Credential.shared.save("fixture-b")
        store.userInfo = .object(["name": .string("Account B"), "email": .string("b@example.invalid")])
        do { try await oldAccount.value; XCTFail("A stale response must not update the new account") }
        catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
        XCTAssertEqual(store.userInfo?["name"].text, "Account B")
    }

    @MainActor func testProfileAvatarConvertsToBoundedPNG() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2200, height: 1100), format: format).image { context in
            UIColor.orange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 2200, height: 1100))
        }
        let encoded = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
        let png = try profileAvatarPNG(from: encoded)
        XCTAssertEqual(Array(png.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 1024)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 512)
        XCTAssertThrowsError(try profileAvatarPNG(from: Data([0, 1, 2])))
        XCTAssertThrowsError(try profileAvatarPNG(from: Data()))
    }

    @MainActor func testLoginUpdatesObservationAndIsolatesAccountChanges() async throws {
        setenv("INFOHUB_TEST_FAKE_CREDENTIALS", "1", 1)
        let defaults = UserDefaults.standard
        let keys = ["native.email", "native.syncEnabled", "native.syncVersion", "native.lastSync"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let originalToken = Credential.shared.token
        Credential.shared.clear()
        defer {
            Credential.shared.clear()
            if let originalToken { try? Credential.shared.save(originalToken) }
            for (key, value) in zip(keys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
            AuthFixtureProtocol.onDelayed = nil
            AuthFixtureProtocol.onRestore = nil
            unsetenv("INFOHUB_TEST_FAKE_CREDENTIALS")
        }
        for key in keys { defaults.removeObject(forKey: key) }
        defaults.set("not-a-fixture-token", forKey: "fixture.authToken")
        XCTAssertNil(Credential.shared.token)
        defaults.removeObject(forKey: "fixture.authToken")
        do { _ = try await API().request("user/me"); XCTFail("Fixtures must not contact production") } catch {}
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuthFixtureProtocol.self]
        let api = API(baseURL: URL(string: "https://fixture.invalid/api")!, session: URLSession(configuration: configuration))
        let suite = "login-overview-\(UUID().uuidString)"
        let overviewDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { overviewDefaults.removePersistentDomain(forName: suite) }
        let store = AppStore(api: api, overviewDefaults: overviewDefaults)
        XCTAssertFalse(store.loggedIn)
        AuthFixtureProtocol.signInToken = "fixture-a"
        let loginChanged = expectation(description: "Login is observable")
        withObservationTracking { _ = store.loggedIn } onChange: { loginChanged.fulfill() }
        try await store.signIn(email: "a@example.invalid", code: "123456")
        await fulfillment(of: [loginChanged], timeout: 2)
        XCTAssertTrue(store.loggedIn)
        XCTAssertEqual(Credential.shared.token, "fixture-a")
        XCTAssertEqual(store.email, "a@example.invalid")
        XCTAssertTrue(AppStore(api: api).loggedIn, "A new store sees the persisted credential")

        let expired = expectation(description: "Expiration is observable")
        withObservationTracking { _ = store.loggedIn } onChange: { expired.fulfill() }
        do { _ = try await api.request("protected"); XCTFail("Expected 401") } catch {}
        await fulfillment(of: [expired], timeout: 2)
        XCTAssertFalse(store.loggedIn)

        try await store.signIn(email: "a@example.invalid", code: "123456")
        store.syncEnabled = true
        defaults.set("a-version", forKey: "native.syncVersion")
        let original = Channel(.object(["id": .string("local"), "title": .string("Local"), "isRss": .bool(true), "enable": .bool(true)]))
        store.channels = [original]
        let requested = expectation(description: "Old request started")
        AuthFixtureProtocol.onDelayed = { requested.fulfill() }
        let stale = Task { try await api.request("delayed-unauthorized") }
        await fulfillment(of: [requested], timeout: 2)
        AuthFixtureProtocol.signInToken = "fixture-b"
        try await store.signIn(email: "b@example.invalid", code: "123456")
        XCTAssertEqual(Credential.shared.token, "fixture-b")
        do { _ = try await stale.value; XCTFail("Expected stale 401") } catch {}
        XCTAssertTrue(store.loggedIn, "A stale 401 must not clear the new account")
        XCTAssertEqual(store.email, "b@example.invalid")
        XCTAssertFalse(store.syncEnabled)
        XCTAssertNil(defaults.string(forKey: "native.syncVersion"))
        XCTAssertEqual(store.channels.map(\.id), ["local"])

        AuthFixtureProtocol.signInToken = "fixture-a"
        try await store.signIn(email: "a@example.invalid", code: "123456")
        let restoring = expectation(description: "Old restore started")
        AuthFixtureProtocol.onRestore = { restoring.fulfill() }
        let restore = Task { try await store.sync(download: true) }
        await fulfillment(of: [restoring], timeout: 2)
        AuthFixtureProtocol.signInToken = "fixture-b"
        try await store.signIn(email: "b@example.invalid", code: "123456")
        do {
            try await restore.value
            XCTFail("An old account's restore must not report success")
        } catch is CancellationError {}
        XCTAssertEqual(store.channels.map(\.id), ["local"], "The prior account's delayed restore must not replace local data")
        store.signOut()
        XCTAssertFalse(store.loggedIn)
        XCTAssertEqual(store.channels.map(\.id), ["local"], "Sign-out retains local subscriptions")
    }

    func testRSSCardContentAndSafeThumbnail() {
        let item = NewsItem(raw: .object(["description": .string("<p>Hello&nbsp; world &amp; friends</p>"),
                                         "thumbnail": .string("/images/example.png")]), index: 0)
        XCTAssertEqual(item.rssSummary, "Hello world & friends")
        let escaped = NewsItem(raw: .object(["description": .string("新闻电#8195;通讯 &#8195; 正文 #8195;")]), index: 0)
        XCTAssertEqual(escaped.rssSummary, "新闻电 通讯 正文 #8195;")
        for (description, expected) in [("同一个标题", ""), ("新闻聚焦｜同一个标题", ""),
                                        ("同一个标题：附带的详细内容", "同一个标题：附带的详细内容")] {
            let story = NewsItem(raw: .object(["title": .string("同一个标题"), "description": .string(description)]), index: 0)
            XCTAssertEqual(story.rssCardSummary, expected)
        }
        XCTAssertEqual(item.rssThumbnail(feedURL: "https://example.invalid/rss/feed.xml")?.absoluteString, "https://example.invalid/images/example.png")
        let unsafe = NewsItem(raw: .object(["thumbnail": .string("javascript:alert(1)")]), index: 0)
        XCTAssertNil(unsafe.rssThumbnail(feedURL: "https://example.invalid/feed"))
        XCTAssertNil(item.rssThumbnail(feedURL: "file:///private/feed"))
        for (title, topic, headline) in [
            ("[分享创造] 做了一个工具", "分享创造", "做了一个工具"),
            ("[iPhone]使用心得", "iPhone", "使用心得"),
            ("没有分类的标题", nil, "没有分类的标题"),
            ("[未完成的标题", nil, "[未完成的标题"),
            ("[] 空分类", nil, "[] 空分类"),
            ("[只有分类]", nil, "[只有分类]")
        ] as [(String, String?, String)] {
            let item = NewsItem(raw: .object(["title": .string(title)]), index: 0)
            XCTAssertEqual(item.rssTitleParts.topic, topic)
            XCTAssertEqual(item.rssTitleParts.headline, headline)
        }
    }
    func testOverviewRSSUsesOneLayoutPerFeed() throws {
        let channel = Channel(.object(["isRss": .bool(true), "rssUrl": .string("https://example.invalid/feed.xml")]))
        let feeds = JSON.object([channel.rssURL: .object(["originLink": .string("https://example.invalid/news/")])])
        func group(_ thumbnails: [String]) throws -> OverviewRSSGroup {
            let items = thumbnails.enumerated().map { index, thumbnail in
                NewsItem(raw: .object(["title": .string("Story \(index)"), "link": .string("https://example.invalid/\(index)"),
                                       "thumbnail": .string(thumbnail)]), index: index)
            }
            return try XCTUnwrap(OverviewRSSGroup.groups(for: [channel], feeds: feeds) { _ in items }.first)
        }
        let cards = try group(["one.jpg", "two.jpg", "three.jpg", "four.jpg", "five.jpg", ""])
        XCTAssertTrue(cards.showsCovers)
        XCTAssertEqual(cards.stories.map(\.item.index), [0, 1, 2])
        XCTAssertEqual(cards.stories.first?.thumbnail?.absoluteString, "https://example.invalid/news/one.jpg")
        for last in ["", "./one.jpg", "javascript:alert(1)"] {
            let list = try group(["one.jpg", "two.jpg", "three.jpg", "four.jpg", last, "six.jpg"])
            XCTAssertFalse(list.showsCovers)
            XCTAssertEqual(list.stories.map(\.item.index), [0, 1, 2, 3, 4])
        }
    }

    func testOverviewRSSSkipsInvalidAndRepeatedStories() {
        let channels = ["a", "b", "c"].map { Channel(.object(["isRss": .bool(true), "id": .string($0),
                                                               "rssUrl": .string("https://example.invalid/\($0)")])) }
        func story(_ link: String, _ index: Int, title: String = "News") -> NewsItem {
            NewsItem(raw: .object(["title": .string(title), "link": .string(link), "thumbnail": .string("/cover.jpg")]), index: index)
        }
        let articles = [story("file:///private", 0), story("https://example.invalid/empty", 1, title: " "),
                        story("https://example.invalid/1", 2), story("https://example.invalid/1", 3)]
        let groups = OverviewRSSGroup.groups(for: channels, feeds: .null) { channel in
            channel.id == "b" ? articles + [story("https://example.invalid/2", 4)] : articles
        }
        XCTAssertEqual(groups.map(\.id), ["a", "b"])
        XCTAssertEqual(groups.map(\.showsCovers), [true, false])
        XCTAssertEqual(groups.map { $0.stories.map(\.item.index) }, [[2], [4]])
    }

    func testRSSSameDayRequiresAllDates() {
        func item(_ date: String, _ index: Int) -> NewsItem {
            NewsItem(raw: .object(["publishDate": .string(date)]), index: index)
        }
        XCTAssertFalse(rssItemsShareDay([]))
        XCTAssertTrue(rssItemsShareDay([item("2026-10-08 09:30", 0), item("2026-10-08 10:30", 1)]))
        XCTAssertFalse(rssItemsShareDay([item("2026-10-08 09:30", 0), item("2026-10-09 09:30", 1)]))
        XCTAssertFalse(rssItemsShareDay([item("2026-10-08 09:30", 0), item("invalid", 1)]))
    }
    @MainActor func testRSSListLongTitlesStayOnOneLine() throws {
        let store = AppStore()
        let player = PodcastPlayer()
        let short = NewsItem(raw: .object(["title": .string("短标题"), "publishDate": .string("2026-10-29T10:00:00Z")]), index: 0)
        let long = NewsItem(raw: .object(["title": .string(String(repeating: "这是很长的新闻标题", count: 12)),
                                         "publishDate": .string("2026-10-29T10:00:00Z")]), index: 1)
        for width in [CGFloat(280), 390] {
            for density in [FeedDensity.standard, .spacious] {
                for textSize in [DynamicTypeSize.large, .accessibility3] {
                    func height(_ item: NewsItem) throws -> CGFloat {
                        let renderer = ImageRenderer(content: NewsRow(item: item, channel: "rss", density: density)
                            .environment(store).environment(player).environment(\.dynamicTypeSize, textSize).frame(width: width))
                        renderer.scale = 2
                        return try XCTUnwrap(renderer.uiImage).size.height
                    }
                    let shortHeight = try height(short)
                    XCTAssertGreaterThanOrEqual(shortHeight, 44)
                    XCTAssertEqual(try height(long), shortHeight, accuracy: 0.5,
                                   "Long RSS headlines must not add a second line or move the date")
                }
            }
        }
    }
    func testSettingsIllustrationsAreBundled() throws {
        for name in ["appearance", "reading", "sync", "feedback", "website", "terms", "privacy", "version"] {
            let icon = try XCTUnwrap(UIImage(named: "settings-\(name)"), name)
            XCTAssertEqual(icon.size, CGSize(width: 24, height: 24), name)
            XCTAssertEqual(icon.renderingMode, .alwaysTemplate, name)
        }
    }
    @MainActor func testWeiboTabUsesSingleLineRowsWithFullTouchTargets() throws {
        let store = AppStore()
        let player = PodcastPlayer()
        let originalSize = store.readingSize
        defer { store.readingSize = originalSize }
        for readingSize in ["small", "system", "large"] {
            store.readingSize = readingSize
            for scheme in [ColorScheme.light, .dark] {
                for headline in ["微博热榜", String(repeating: "这是一条需要换行的微博新闻标题", count: 3)] {
                    let item = NewsItem(raw: .object(["title": .string(headline), "url": .string("https://example.org/news"),
                        "properties": .object(["viewers": .number(1234000)])]), index: 0)
                    func render(overview: Bool) throws -> UIImage {
                        let renderer = ImageRenderer(content: NewsRow(item: item, channel: "sina", density: store.feedDensity, isOverview: overview)
                            .environment(store).environment(player).environment(\.dynamicTypeSize, .large)
                            .environment(\.colorScheme, scheme).frame(width: 390))
                        renderer.scale = 2
                        return try XCTUnwrap(renderer.uiImage)
                    }
                    let overview = try render(overview: true)
                    let full = try render(overview: false)
                    XCTAssertEqual(full.size.height, readingSize == "small" ? 44 : 48, accuracy: 0.5,
                                   "Small text removes the extra padding while keeping the 44pt target")
                    if headline == "微博热榜" {
                        XCTAssertEqual(overview.size.height, 44, accuracy: 0.5)
                    } else {
                        XCTAssertGreaterThan(overview.size.height, 44, "Long headlines still wrap in the overview")
                    }
                    let attachment = XCTAttachment(image: full)
                    attachment.name = "Weibo-tight-row-\(scheme)-\(readingSize)-\(headline == "微博热榜" ? "short" : "long")"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }
    @MainActor func testReaderUsesWebPageBackgroundForBothControlAppearances() {
        let state = ReaderState()
        XCTAssertEqual(state.surface.scheme, .light, "WebKit starts with a white canvas")
        for (background, scheme) in [(UIColor.white, ColorScheme.light),
                                     (UIColor(white: 0.13, alpha: 1), .dark),
                                     (UIColor.systemYellow, .light),
                                     (UIColor.black, .dark)] {
            let surface = ReaderSurface(background: background)
            XCTAssertEqual(surface.background, Color(uiColor: background))
            XCTAssertEqual(surface.scheme, scheme)
        }
    }

    @MainActor func testAppSceneKeepsStandardTextSizeForPresentedHosts() throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        XCTAssertFalse(scenes.isEmpty)
        for scene in scenes {
            XCTAssertEqual(scene.traitOverrides.preferredContentSizeCategory, .large)
            XCTAssertEqual(scene.traitCollection.preferredContentSizeCategory, .large)
        }
    }
    @MainActor func testOverviewSettingsPreserveExtensionChoicesAndSubscriptions() throws {
        let input = #"""
        {"showSectionTitles":true,"order":["技术榜单","开源与技术","热点与市场"],
         "hidden":["市场动态","影音生活"],"hiddenChannels":["zhihu","future-channel"],
         "hiddenDetails":["sina:热搜","rss-a:最新文章"]}
        """#
        var settings = try JSONDecoder().decode(OverviewSettings.self, from: Data(input.utf8))
        XCTAssertEqual(settings.order, [.technology, .headlines, .reading, .media, .subscriptions])
        XCTAssertTrue(settings.showSectionTitles)
        XCTAssertEqual(settings.hiddenChannels, ["stock", "preciousMetals", "polymarket", "zhihu", "future-channel"])
        let weibo = Channel(.object(["channelCode": .string("sina"), "enable": .bool(false)]))
        let feed = Channel(.object(["isRss": .bool(true), "id": .string("rss-a"), "enable": .bool(true)]))
        let disabledFeed = Channel(.object(["isRss": .bool(true), "id": .string("rss-b"), "enable": .bool(false)]))
        let catalog = [weibo, feed, disabledFeed, Channel(.object(["channelCode": .string("featured")]))]
        XCTAssertFalse(settings.hasSelection(in: catalog))
        settings.setVisible(true, channel: weibo)
        XCTAssertTrue(settings.hasSelection(in: catalog))
        XCTAssertEqual(settings.visibleChannels(in: .headlines, catalog: catalog), [weibo])
        XCTAssertFalse(weibo.enabled)
        settings.setVisible(true, channel: feed)
        settings.setVisible(false, section: .headlines)
        XCTAssertEqual(settings.visibleChannels(in: .subscriptions, catalog: catalog), [feed])
        XCTAssertTrue(settings.hiddenDetails.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(OverviewSettings.self, from: JSONEncoder().encode(settings)), settings)
        XCTAssertTrue(OverviewSection.media.codes.contains(ApplePodcasts.code))
        XCTAssertTrue(OverviewSection.technology.codes.contains(CodexRadar.code))
    }

    func testOverviewCoversAllTabsAndHonorsMarketPreferences() throws {
        let codes = OverviewSection.allCases.flatMap(\.codes)
        XCTAssertEqual(Set(codes), Channel.codes.subtracting(["featured"]))
        XCTAssertEqual(Set(codes).count, codes.count)
        let metals = Channel(.object(["channelCode": .string(PreciousMetals.code)]))
        let events = Channel(.object(["channelCode": .string(Polymarket.code)]))
        let catalog = [events, metals]
        var settings = OverviewSettings()
        XCTAssertEqual(settings.visibleChannels(in: .headlines, catalog: catalog), [metals, events])
        XCTAssertTrue(settings.marketPreviews(in: []).isEmpty)
        settings.hiddenDetails = ["preciousMetals:金银报价", "polymarket:热门预测"]
        XCTAssertTrue(settings.marketPreviews(in: catalog).isEmpty)
        settings.setVisible(true, channel: events)
        XCTAssertEqual(settings.marketPreviews(in: catalog), [Polymarket.code])
        settings.setVisible(false, section: .headlines)
        XCTAssertTrue(settings.marketPreviews(in: catalog).isEmpty)
    }

    @MainActor func testOverviewMarketsLoadIndependentlyAndKeepPreviousQuotesOnFailure() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel(); ProfileFixtureProtocol.handler = nil }
        let api = API(baseURL: try XCTUnwrap(URL(string: "https://profile.invalid/api")), session: session)
        let markets = OverviewMarkets()
        let sources: Set<String> = [PreciousMetals.code, Polymarket.code]
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/news/precious-metals/intraday")
            return (200, #"""
            {"date":"2026-12-14","timeZone":"Asia/Shanghai","series":{
              "goldCnyGram":{"symbol":"Au(T+D)","prices":{"2026-12-11T22:00":700,"2026-12-12T00:00":800,"2026-12-12T02:29":808}},
              "silverCnyGram":{"symbol":"Ag(T+D)","prices":{"2026-12-12T00:00":10,"2026-12-12T02:28":9.5}}
            }}
            """#, 0)
        }
        await markets.load([PreciousMetals.code], using: api)
        let quotes = try XCTUnwrap(markets.quotes)
        XCTAssertEqual(quotes.map(\.quote.tick.display), ["12/12 02:29", "12/12 02:28"])
        XCTAssertEqual(try XCTUnwrap(quotes.first?.change), 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(quotes.last?.change), -5, accuracy: 0.001)
        XCTAssertNil(markets.events)
        ProfileFixtureProtocol.handler = { request in
            if request.url?.path == "/api/news/precious-metals/intraday" { return (503, "", 0) }
            XCTAssertEqual(request.url?.path, "/polymarket/api/events")
            return (200, #"""
            {"events":[
              {"slug":"a","title":"First","volume24hUsd":0,"outcomes":[{"label":"Yes","probability":0.2},{"label":"No","probability":0.8}]},
              {"slug":"a","title":"Duplicate","outcomes":[{"label":"Yes","probability":1}]},
              {"slug":"b","title":"Second","outcomes":[{"label":"Yes","probability":0.5}]},
              {"slug":"c","title":"Third","outcomes":[{"label":"Yes","probability":0.6}]},
              {"slug":"d","title":"Fourth","outcomes":[{"label":"Yes","probability":0.7}]}
            ]}
            """#, 0)
        }
        await markets.load(sources, using: api, refresh: true)
        XCTAssertEqual(markets.failures, [PreciousMetals.code])
        XCTAssertEqual(markets.quotes?.map(\.quote.price), [808, 9.5])
        XCTAssertEqual(markets.events?.map(\.id), ["a", "b", "c"])
        let first = try XCTUnwrap(markets.events?.first)
        XCTAssertEqual(first.outcomes[first.leader].label, "否")
        XCTAssertEqual(first.volume, 0)
        ProfileFixtureProtocol.handler = { _ in XCTFail("Hidden and cached previews should skip requests"); return (500, "", 0) }
        await markets.load([Polymarket.code], using: api)
        await markets.load([], using: api, refresh: true)
        XCTAssertFalse(markets.failedWithoutPreview(PreciousMetals.code))

        let fresh = OverviewMarkets()
        ProfileFixtureProtocol.handler = { _ in (503, "", 0) }
        await fresh.load(sources, using: api)
        XCTAssertTrue(fresh.failedWithoutPreview(PreciousMetals.code))
        XCTAssertTrue(fresh.failedWithoutPreview(Polymarket.code))
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/polymarket/api/events")
            return (200, #"{"events":[]}"#, 0)
        }
        await fresh.load([Polymarket.code], using: api, refresh: true)
        XCTAssertFalse(fresh.failedWithoutPreview(Polymarket.code))
        XCTAssertTrue(fresh.failedWithoutPreview(PreciousMetals.code))
        XCTAssertEqual(fresh.events?.count, 0)
    }

    @MainActor func testOverviewSyncPreservesBothCopiesAndSeparatesAccounts() async throws {
        let suite = "overview-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let preferences = OverviewPreferences(defaults: defaults)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProfileFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        let api = API(baseURL: URL(string: "https://profile.invalid/api")!, session: session)
        setenv("INFOHUB_TEST_FAKE_CREDENTIALS", "1", 1)
        let originalToken = Credential.shared.token
        defer {
            session.invalidateAndCancel()
            ProfileFixtureProtocol.handler = nil
            defaults.removePersistentDomain(forName: suite)
            Credential.shared.clear()
            if let originalToken { try? Credential.shared.save(originalToken) }
            unsetenv("INFOHUB_TEST_FAKE_CREDENTIALS")
        }

        let account = "a@example.invalid"
        var local = OverviewSettings()
        local.hidden = [.media]
        try preferences.save(local)
        XCTAssertNil(preferences.sync(api: api, email: "", enabled: true))
        try Credential.shared.save("fixture-overview")
        preferences.activate(email: account)
        XCTAssertEqual(preferences.saved, local)
        XCTAssertNil(preferences.sync(api: api, email: account, enabled: false))
        XCTAssertNil(preferences.sync(api: api, email: "b@example.invalid", enabled: true))

        let uploaded = expectation(description: "Upload only the guest's saved layout")
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/user/overview-settings")
            if request.httpMethod == "GET" { return (200, #"{"content":null,"version":null}"#, 0) }
            XCTAssertEqual(request.httpMethod, "PUT")
            let body = try? JSONDecoder().decode(JSON.self, from: request.httpBody ?? Data())
            XCTAssertEqual(body?.object["expectedVersion"], .null)
            XCTAssertEqual(body?["content"]["hidden"], .array([.string("影音生活")]))
            uploaded.fulfill()
            return (200, #"{"version":1,"content":{"order":["热点与市场","阅读与见闻","开源与技术","影音生活","我的订阅"],"hidden":["影音生活"],"hiddenChannels":[],"hiddenDetails":[],"showSectionTitles":false}}"#, 0)
        }
        await preferences.sync(api: api, email: account, enabled: true)?.value
        await fulfillment(of: [uploaded], timeout: 2)
        XCTAssertNil(preferences.issue)

        let cloud = #"{"version":2,"content":{"order":["影音生活"],"hidden":[],"hiddenChannels":["sina"],"hiddenDetails":[],"showSectionTitles":true}}"#
        local.hidden = [.reading]
        try preferences.save(local)
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET", "A conflict needs an explicit choice")
            return (200, cloud, 0)
        }
        await preferences.sync(api: api, email: account, enabled: true)?.value
        guard case .conflict(let remote, version: 2) = preferences.issue else { return XCTFail("Expected a conflict") }
        XCTAssertEqual(preferences.saved, local)
        XCTAssertEqual(remote.order.first, .media)

        var versionChanged = false
        ProfileFixtureProtocol.handler = { request in
            if request.httpMethod == "PUT" {
                let body = try? JSONDecoder().decode(JSON.self, from: request.httpBody ?? Data())
                XCTAssertEqual(body?["expectedVersion"], .number(2))
                XCTAssertFalse(versionChanged, "A stale choice must never overwrite the latest cloud update")
                versionChanged = true
                return (409, "{}", 0)
            }
            let latest = cloud.replacingOccurrences(of: #""version":2"#, with: #""version":3"#)
            return (200, versionChanged ? latest : cloud, 0)
        }
        await preferences.sync(api: api, email: account, enabled: true, keepLocalVersion: 2)?.value
        guard case .conflict(_, version: 3) = preferences.issue else { return XCTFail("Expected a fresh comparison") }
        XCTAssertEqual(preferences.saved, local)
        try preferences.useCloudCopy()
        XCTAssertEqual(OverviewPreferences(defaults: defaults).saved, remote)

        let started = expectation(description: "Pending sync for A")
        ProfileFixtureProtocol.handler = { _ in
            started.fulfill()
            return (200, cloud, 0.2)
        }
        let pending = preferences.sync(api: api, email: account, enabled: true)
        await fulfillment(of: [started], timeout: 2)
        preferences.activate(email: "b@example.invalid")
        XCTAssertNil(preferences.saved)
        try preferences.save(local)
        await pending?.value
        XCTAssertEqual(preferences.saved, local)
        preferences.activate(email: account.uppercased())
        XCTAssertEqual(preferences.saved, remote)
    }

    @MainActor func testSwipePreviewClampsAndReverses() {
        let channels = ["featured", "sina", "zhihu"].map { Channel(.object(["channelCode": .string($0)])) }
        let swipe = ChannelSwipe()
        swipe.update(page: -0.2, channels: channels)
        XCTAssertEqual(swipe.page, 0)
        swipe.update(page: 1.49, channels: channels)
        XCTAssertEqual(swipe.highlightedID, "sina")
        swipe.update(page: 1.51, channels: channels)
        XCTAssertEqual(swipe.highlightedID, "zhihu")
        swipe.update(page: 1.1, channels: channels)
        XCTAssertEqual(swipe.highlightedID, "sina")
        swipe.update(page: .nan, channels: channels)
        XCTAssertEqual(swipe.page, 1.1)
        swipe.update(page: 3.2, channels: channels)
        XCTAssertEqual(swipe.page, 2)
        swipe.reset()
        XCTAssertNil(swipe.highlightedID)
        XCTAssertNil(swipe.page)
    }

    @MainActor func testFeedCacheInvalidationAfterRefreshAndRSSChange() {
        let store = AppStore()
        let channel = Channel(.object(["channelCode": .string("sina")]))
        let first = JSON.array([.object(["title": .string("First")])])
        let second = JSON.array([.object(["title": .string("Second")])])
        store.news["sina"] = first
        XCTAssertEqual(store.items(for: channel).first?.title, "First")
        store.news["sina"] = second
        XCTAssertEqual(store.items(for: channel).first?.title, "Second")
        var rss = Channel(.object(["isRss": .bool(true), "id": .string("rss"), "rssUrl": .string("a")]))
        store.rss = .object(["a": .object(["items": first]), "b": .object(["items": second])])
        XCTAssertEqual(store.items(for: rss).first?.title, "First")
        rss.raw["rssUrl"] = .string("b")
        XCTAssertEqual(store.items(for: rss).first?.title, "Second")
        store.rss = .object([:])
        XCTAssertTrue(store.items(for: rss).isEmpty)
    }

    @MainActor func testOverviewArticleCoverKeepsLandscapeRatio() throws {
        let wideArtwork = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
            UIColor.green.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 110, y: 60, width: 80, height: 80))
        }
        let cover = Color.clear.frame(width: 140, height: 140 / 1.5).overlay {
            GeometryReader { geometry in
                Image(uiImage: wideArtwork).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
        }.clipped()
        for width in [280, 390] {
            for (copyHeight, topInset) in [60, 94, 132, 210].flatMap({ height in [0, 8, 14].map { (height, $0) } }) {
                for coverFirst in [true, false] {
                    let renderer = ImageRenderer(content: OverviewArticleLayout(coverFirst: coverFirst, spacing: coverFirst ? 14 : 12,
                                                                                coverTopInset: CGFloat(topInset)) {
                        if coverFirst { cover }
                        Color.green.frame(height: CGFloat(copyHeight))
                        if !coverFirst { cover }
                    }.frame(width: CGFloat(width)))
                    renderer.scale = 3
                    let image = try XCTUnwrap(renderer.cgImage)
                    let height = max(copyHeight * 3, topInset * 3 + 280)
                    let pixelWidth = width * 3
                    XCTAssertEqual(image.width, pixelWidth)
                    XCTAssertEqual(image.height, height, "The row accommodates both the fixed-ratio cover and longer text")
                    var pixels = [UInt8](repeating: 0, count: pixelWidth * height * 4)
                    try pixels.withUnsafeMutableBytes { bytes in
                        let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: pixelWidth, height: height,
                            bitsPerComponent: 8, bytesPerRow: pixelWidth * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
                        context.draw(image, in: CGRect(x: 0, y: 0, width: pixelWidth, height: height))
                    }
                    let x = coverFirst ? 210 : pixelWidth - 210
                    let textX = coverFirst ? pixelWidth - 10 : 10
                    var textRows = [Int]()
                    var artworkRows = 0
                    var transparentRows = 0
                    for y in 0..<height {
                        let offset = (y * pixelWidth + x) * 4
                        if pixels[(y * pixelWidth + textX) * 4 + 3] == 255 { textRows.append(y) }
                        if pixels[offset + 3] == 255 { artworkRows += 1 }
                        if pixels[offset + 3] == 0 { transparentRows += 1 }
                    }
                    XCTAssertEqual(artworkRows, 280, "The 420px-wide artwork is always 280px high (3:2)")
                    XCTAssertEqual(transparentRows, height - 280, "Longer copy must not stretch the artwork")
                    var minX = pixelWidth, maxX = 0, minY = height, maxY = 0
                    let coverStart = coverFirst ? 0 : pixelWidth - 420
                    for y in 0..<height {
                        for x in coverStart..<(coverStart + 420) {
                            let offset = (y * pixelWidth + x) * 4
                            if pixels[offset] < 10 && pixels[offset + 1] > 240 && pixels[offset + 2] < 10 {
                                minX = min(minX, x); maxX = max(maxX, x)
                                minY = min(minY, y); maxY = max(maxY, y)
                            }
                        }
                    }
                    let textStart = try XCTUnwrap(textRows.first)
                    let textEnd = try XCTUnwrap(textRows.last)
                    XCTAssertEqual(textStart + textEnd, height - 1, accuracy: 2, "Center the text block when the cover is taller")
                    XCTAssertEqual(minY + maxY, textStart + topInset * 3 + textEnd, accuracy: 2,
                                   "Center the artwork on visible text, excluding the shortcut's top padding")
                    XCTAssertGreaterThan(maxX - minX, 100)
                    XCTAssertEqual(maxX - minX, maxY - minY, accuracy: 1, "A source circle must remain circular, not become an ellipse")
                }
            }
        }
        let textOnly = ImageRenderer(content: OverviewArticleLayout {
            Color.green.frame(height: 60)
        }.frame(width: 280))
        textOnly.scale = 1
        XCTAssertEqual(try XCTUnwrap(textOnly.cgImage).height, 60, "Image-less rows keep their natural height")
    }
    @MainActor func testBackToTopInterruptsNativeScrollingAndKeepsPagerPosition() async throws {
        guard #available(iOS 17.4, *) else { throw XCTSkip("Scroll-animation state is available from iOS 17.4") }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        window.rootViewController = root
        window.isHidden = false
        defer { window.isHidden = true }
        let pager = UIScrollView(frame: window.bounds)
        pager.contentInsetAdjustmentBehavior = .never
        pager.contentSize = CGSize(width: window.bounds.width * 2, height: window.bounds.height)
        root.view.addSubview(pager)
        let feed = UIScrollView(frame: CGRect(x: 0, y: 0, width: 350, height: 500))
        feed.contentInsetAdjustmentBehavior = .never
        feed.contentInset = UIEdgeInsets(top: 37, left: 0, bottom: 120, right: 0)
        feed.contentSize = CGSize(width: 700, height: 4000)
        pager.addSubview(feed)
        pager.setContentOffset(CGPoint(x: 30, y: 0), animated: false)
        let anchor = UIView()
        feed.addSubview(anchor)
        let controller = FeedScrollController()
        controller.anchor = anchor
        for animatedReturn in [false, true] {
            feed.setContentOffset(CGPoint(x: 12, y: 600), animated: false)
            feed.setContentOffset(CGPoint(x: 12, y: 2600), animated: true)
            try await Task.sleep(for: .milliseconds(50))
            XCTAssertTrue(feed.isScrollAnimating, "Exercise a moving native scroll view, not an idle one")
            XCTAssertTrue(controller.scrollToTop(animated: animatedReturn))
            if !animatedReturn { XCTAssertFalse(feed.isScrollAnimating, "Reduced motion must stop immediately") }
            try await Task.sleep(for: .seconds(1))
            XCTAssertEqual(feed.contentOffset.y, -feed.adjustedContentInset.top, accuracy: 0.5)
            XCTAssertEqual(feed.contentOffset.x, 12, accuracy: 0.5)
            XCTAssertEqual(pager.contentOffset, CGPoint(x: 30, y: 0), "Only the nearest feed may be scrolled")
            XCTAssertFalse(feed.isScrollAnimating)
        }
        anchor.removeFromSuperview()
        XCTAssertFalse(controller.scrollToTop(animated: false), "An unmounted anchor must use the proxy fallback")
    }
    @MainActor func testLaunchScreenUsesOriginalArtworkWithoutCropping() throws {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") as? String, "LaunchScreen")
        let controller = try XCTUnwrap(UIStoryboard(name: "LaunchScreen", bundle: .main).instantiateInitialViewController())
        let view = try XCTUnwrap(controller.view)
        let artwork = try XCTUnwrap(view.subviews.compactMap { $0 as? UIImageView }.first)
        XCTAssertNotNil(artwork.image)
        XCTAssertEqual(artwork.image?.size, CGSize(width: 390, height: 844))
        XCTAssertEqual(artwork.contentMode, .scaleAspectFit)
        for style in [UIUserInterfaceStyle.light, .dark] {
            controller.overrideUserInterfaceStyle = style
            for size in [CGSize(width: 440, height: 956), CGSize(width: 956, height: 440), CGSize(width: 1024, height: 1366)] {
                view.frame = CGRect(origin: .zero, size: size)
                view.setNeedsLayout(); view.layoutIfNeeded()
                XCTAssertEqual(artwork.frame, view.bounds)
                XCTAssertEqual(view.backgroundColor?.resolvedColor(with: view.traitCollection), UIColor.white)
                let image = UIGraphicsImageRenderer(size: size).image { context in view.layer.render(in: context.cgContext) }
                let attachment = XCTAttachment(image: image)
                attachment.name = "Launch-\(style.rawValue)-\(Int(size.width))x\(Int(size.height))"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
    }
    @MainActor func testListSpacingIgnoresLegacyPreference() {
        let defaults = UserDefaults.standard
        let original = defaults.object(forKey: "native.feedDensity")
        let originalSize = defaults.object(forKey: "native.readingSize")
        defer {
            defaults.set(original, forKey: "native.feedDensity")
            defaults.set(originalSize, forKey: "native.readingSize")
        }
        for legacy in ["compact", "standard", "spacious"] {
            defaults.set(legacy, forKey: "native.feedDensity")
            for (size, scale) in [("small", 0.9), ("system", 1.0), ("large", 1.2)] {
                defaults.set(size, forKey: "native.readingSize")
                let store = AppStore()
                XCTAssertEqual(store.feedDensity, size == "small" ? .compact : .standard)
                XCTAssertEqual(store.readingScale, CGFloat(scale))
            }
        }
    }

    @MainActor func testSmallReadingSizeTightensNewsRowsWithoutShrinkingTouchTargets() throws {
        let store = AppStore()
        let player = PodcastPlayer()
        let original = UserDefaults.standard.object(forKey: "native.readingSize")
        defer { UserDefaults.standard.set(original, forKey: "native.readingSize") }
        let item = NewsItem(raw: .object(["title": .string("短标题"), "rankNum": .number(1),
                                          "brief": .string("测试摘要"), "author": .string("作者")]), index: 0)
        func height(_ channel: String, size: String) throws -> CGFloat {
            store.readingSize = size
            let renderer = ImageRenderer(content: NewsRow(item: item, channel: channel, density: store.feedDensity)
                .environment(store).environment(player).frame(width: 390))
            return try XCTUnwrap(renderer.uiImage).size.height
        }
        for channel in ["zhihu", "sspai", "36kr", "bilibili", "nnGroup", "history", "doubanMovie",
                        "xiaoyuzhou", ApplePodcasts.code, "arena", "tiobe"] {
            let regular = try height(channel, size: "system")
            let small = try height(channel, size: "small")
            XCTAssertGreaterThanOrEqual(small, 44, channel)
            XCTAssertLessThan(small, regular, channel)
            XCTAssertEqual(try height(channel, size: "system"), regular, channel)
        }
        XCTAssertEqual(try height("rss", size: "small"), 44)
    }
    @MainActor func testRSSSavePrependsAndPreservesEditedPosition() async throws {
        let defaults = UserDefaults.standard
        let keys = ["native.channels", "native.selectedChannel", "native.syncEnabled"]
        let original = keys.map { defaults.object(forKey: $0) }
        XCTAssertTrue(URLProtocol.registerClass(RSSResourceProtocol.self))
        defer {
            URLProtocol.unregisterClass(RSSResourceProtocol.self)
            for (key, value) in zip(keys, original) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let store = AppStore()
        store.syncEnabled = false
        let first = Channel(.object(["channelCode": .string("sina"), "enable": .bool(true)]))
        let existing = Channel(.object(["id": .string("existing-rss"), "isRss": .bool(true), "enable": .bool(false),
                                       "rssUrl": .string("https://example.org/existing.xml"), "customField": .string("keep")]))
        let last = Channel(.object(["channelCode": .string("zhihu"), "enable": .bool(true)]))
        store.channels = [first, existing, last]
        try await store.saveRSS(name: "New feed", url: "https://example.org/new.xml", editing: nil, recommendation: nil)
        let added = try XCTUnwrap(store.channels.first)
        XCTAssertTrue(added.isRSS && added.enabled)
        XCTAssertEqual(added.rssURL, "https://example.org/new.xml")
        XCTAssertEqual(store.channels.dropFirst().map(\.id), [first.id, existing.id, last.id])
        XCTAssertEqual(added.raw["iconUrl"].text, "https://example.org/feed-icon.png")
        let persisted = try JSONDecoder().decode([JSON].self, from: XCTUnwrap(defaults.data(forKey: "native.channels")))
        XCTAssertEqual(persisted.first?["id"].text, added.id)
        store.channels[0].enabled = false
        try await store.saveRSS(name: "Edited feed", url: existing.rssURL, editing: existing, recommendation: nil)
        XCTAssertEqual(store.channels.map(\.id), [added.id, first.id, existing.id, last.id])
        XCTAssertEqual(store.channels[2].title, "Edited feed")
        XCTAssertFalse(store.channels[2].enabled)
        XCTAssertEqual(store.channels[2].raw["customField"].text, "keep")
        do {
            try await store.saveRSS(name: "Duplicate", url: added.rssURL, editing: nil, recommendation: nil)
            XCTFail("Keep duplicate feed validation")
        } catch { XCTAssertEqual(error.localizedDescription, "已订阅此 RSS") }
        do {
            try await store.saveRSS(name: "Invalid", url: "javascript:alert(1)", editing: nil, recommendation: nil)
            XCTFail("Keep HTTP/HTTPS validation")
        } catch { XCTAssertTrue(error.localizedDescription.contains("有效的 HTTP / HTTPS")) }
        XCTAssertEqual(store.channels.count, 4)
        await store.refreshRSS()
    }
    @MainActor func testRSSRecommendationSubscribesOnceAndReenablesExistingFeed() async throws {
        let defaults = UserDefaults.standard
        let keys = ["native.channels", "native.selectedChannel", "native.syncEnabled"]
        let original = keys.map { defaults.object(forKey: $0) }
        XCTAssertTrue(URLProtocol.registerClass(RSSResourceProtocol.self))
        defer {
            URLProtocol.unregisterClass(RSSResourceProtocol.self)
            for (key, value) in zip(keys, original) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let store = AppStore()
        store.syncEnabled = false
        let existing = Channel(.object(["id": .string("existing-recommendation"), "title": .string("My renamed feed"),
            "isRss": .bool(true), "enable": .bool(false), "rssUrl": .string("https://example.org/existing.xml"),
            "iconUrl": .string("https://example.org/existing.png"), "customField": .string("keep")]))
        store.channels = [Channel(.object(["channelCode": .string("sina"), "enable": .bool(true)])), existing]
        let recommendation = JSON.object(["id": .number(42), "title": .string("Recommended feed"), "rssUrl": .string("https://example.org/new.xml")])
        try await store.subscribeRSS(recommendation)
        let added = try XCTUnwrap(store.channels.first)
        XCTAssertEqual(added.title, "Recommended feed")
        XCTAssertTrue(added.enabled)
        XCTAssertEqual(added.raw["iconUrl"].text, "https://example.org/feed-icon.png")
        try await store.subscribeRSS(recommendation)
        XCTAssertEqual(store.channels.count, 3)
        try await store.subscribeRSS(.object(["title": .string("Server name"), "rssUrl": .string(existing.rssURL)]))
        XCTAssertEqual(store.channels.map(\.id), [added.id, "sina", existing.id])
        XCTAssertTrue(store.channels[2].enabled)
        XCTAssertEqual(store.channels[2].title, "My renamed feed")
        XCTAssertEqual(store.channels[2].raw["iconUrl"], existing.raw["iconUrl"])
        XCTAssertEqual(store.channels[2].raw["customField"].text, "keep")
        let persisted = try JSONDecoder().decode([JSON].self, from: XCTUnwrap(defaults.data(forKey: "native.channels")))
        XCTAssertEqual(persisted.map { $0["id"].text }, store.channels.map { $0.raw["id"].text })
        for invalid in [JSON.object(["title": .string("Unsafe"), "rssUrl": .string("javascript:alert(1)")]),
                        .object(["title": .string(" \n"), "rssUrl": .string("https://example.org/empty.xml")])] {
            do { try await store.subscribeRSS(invalid); XCTFail("Invalid recommendations must not be saved") }
            catch { XCTAssertEqual(error.localizedDescription, "推荐来源的名称或订阅地址无效") }
        }
        XCTAssertEqual(store.channels.count, 3)
        await store.refreshRSS()
    }
    @MainActor func testConcurrentRSSRecommendationSavesDoNotCreateDuplicates() async throws {
        let defaults = UserDefaults.standard
        let keys = ["native.channels", "native.selectedChannel", "native.syncEnabled"]
        let original = keys.map { defaults.object(forKey: $0) }
        XCTAssertTrue(URLProtocol.registerClass(RSSResourceProtocol.self))
        defer {
            URLProtocol.unregisterClass(RSSResourceProtocol.self)
            for (key, value) in zip(keys, original) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        let store = AppStore()
        store.syncEnabled = false
        store.channels = []
        let recommendation = JSON.object(["id": .number(42), "title": .string("Concurrent feed"), "rssUrl": .string("https://example.org/concurrent.xml")])
        let first = Task { try await store.subscribeRSS(recommendation) }
        let second = Task { try await store.subscribeRSS(recommendation) }
        var successes = 0
        for task in [first, second] {
            do { try await task.value; successes += 1 }
            catch { XCTAssertEqual(error.localizedDescription, "已订阅此 RSS") }
        }
        XCTAssertGreaterThanOrEqual(successes, 1)
        XCTAssertEqual(store.channels.count, 1)
        XCTAssertEqual(store.channels.first?.rssURL, "https://example.org/concurrent.xml")
        await store.refreshRSS()
    }
    func testRSSMarkKeepsExtensionOriginalColors() throws {
        let image = try XCTUnwrap(UIImage(named: "RSSIcon"))
        XCTAssertNotEqual(image.renderingMode, .alwaysTemplate)
        let rss = Channel(.object(["id": .string("rss-test"), "isRss": .bool(true)]))
        let menu = try XCTUnwrap(ChannelIcon.menuImage(for: rss))
        XCTAssertNotEqual(menu.renderingMode, .alwaysTemplate)
        XCTAssertEqual(menu.size, CGSize(width: 20, height: 20))
    }
    @MainActor func testOriginalProviderReadingMetadata() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 8, hour: 12)))
        let iso = try XCTUnwrap(newsDate("2026-10-08T02:00:00.000Z", calendar: calendar))
        XCTAssertEqual(calendar.component(.hour, from: iso), 10)
        XCTAssertEqual(newsDate(String(iso.timeIntervalSince1970 * 1000), calendar: calendar), iso)
        XCTAssertEqual(newsDate(String(iso.timeIntervalSince1970), calendar: calendar), iso)
        XCTAssertEqual(newsDate("Thu, 08 Oct 2026 02:00:00 +0000", calendar: calendar), iso)
        XCTAssertEqual(publicationTime("2026-10-08 09:30", now: now, calendar: calendar), "今天 09:30")
        XCTAssertEqual(publicationTime("2026-10-07 08:30:00", now: now, calendar: calendar), "昨天 08:30")
        XCTAssertEqual(publicationTime("2026-10-06 08:30", now: now, calendar: calendar), "10-06 08:30")
        XCTAssertEqual(calendar.component(.year, from: try XCTUnwrap(newsDate("12-31 09:00", now: now, calendar: calendar))), 2025)
        XCTAssertNil(newsDate("not a date")); XCTAssertNil(newsDate("")); XCTAssertNil(newsDate("2026-02-30"))
        let leapYearStart = try XCTUnwrap(calendar.date(from: DateComponents(year: 2028, month: 1, day: 1)))
        XCTAssertNil(newsDate("02-29 09:00", now: leapYearStart, calendar: calendar), "Do not normalize an invalid previous-year leap date")
        XCTAssertEqual(publicationTime("unknown", now: now, calendar: calendar), "unknown")
        XCTAssertEqual(NewsItem(raw: .object(["acquisitionTime": .string("2026-10-08 00:00:04")]), index: 0).stockUpdateTime, "2026/10/08 00:00")
        XCTAssertEqual(NewsItem(raw: .object(["acquisitionTime": .string("2026-10-08T02:00:00Z")]), index: 0).stockUpdateTime, "2026/10/08 10:00")
        XCTAssertEqual(NewsItem(raw: .object([:]), index: 0).stockUpdateTime, "未知时间")
        for (seconds, label) in [(0.0, "0分钟"), (3599, "59分钟"), (3600, "1小时"), (4045, "1小时7分钟"), (6104, "1小时41分钟")] {
            XCTAssertEqual(NewsItem(raw: .object(["duration": .number(seconds)]), index: 0).durationText, label)
        }
        let movie = NewsItem(raw: .object(["rate": .string("7.2")]), index: 0)
        XCTAssertEqual(movie.ratingStars, ["star.fill", "star.fill", "star.fill", "star.leadinghalf.filled", "star"])
        XCTAssertEqual(NewsItem(raw: .object(["rate": .string("12")]), index: 0).ratingStars, Array(repeating: "star.fill", count: 5))
        XCTAssertTrue(NewsItem(raw: .object([:]), index: 0).ratingStars.isEmpty)
        let neutral = UIColor(stockBackground(0)), falling = UIColor(stockBackground(-3.5)), rising = UIColor(stockBackground(3.5))
        XCTAssertNotEqual(neutral, falling); XCTAssertNotEqual(neutral, rising); XCTAssertNotEqual(falling, rising)
        for vendor in ["alibaba", "anthropic", "deepseek", "google", "meta", "minimax", "moonshot", "openai", "tencent", "thinky", "xai", "xiaomi", "zai", "stepfun", "upstage"] {
            XCTAssertNotNil(UIImage(named: "arena-\(vendor)"), "Bundle the original Arena logo: \(vendor)")
        }
        let lightLogo = try XCTUnwrap(UIImage(named: "arena-moonshot", in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: .light)))
        let darkLogo = try XCTUnwrap(UIImage(named: "arena-moonshot", in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: .dark)))
        XCTAssertNotEqual(try XCTUnwrap(lightLogo.pngData()), try XCTUnwrap(darkLogo.pngData()), "Keep the blue element but adapt the dark mark for contrast")
        XCTAssertEqual(UIImage(named: "arena-stepfun")?.renderingMode, .alwaysTemplate)
    }
    func testDoubanStarPaletteMatchesExtensionThresholds() {
        for rate in [0.0, 3.9, 4] {
            XCTAssertEqual(movieStarColor(rate), Color(red: 153.0 / 255, green: 169.0 / 255, blue: 191.0 / 255))
        }
        for rate in [4.1, 7.2, 7.9] {
            XCTAssertEqual(movieStarColor(rate), Color(red: 247.0 / 255, green: 186.0 / 255, blue: 42.0 / 255))
        }
        for rate in [8.0, 9.5, 10, 12] {
            XCTAssertEqual(movieStarColor(rate), Color(red: 1, green: 153.0 / 255, blue: 0))
        }
    }
    func testFullPlayerCoverUpgradesOnlyKnownProviderVariants() throws {
        for host in ["image.xyzcdn.net", "bts-image.xyzcdn.net"] {
            for variant in ["thumbnail", "small", "middle", "large"] {
                let cover = "https://\(host)/folder/cover.png@\(variant)?token=keep%2Bthis#cover"
                let item = NewsItem(raw: .object(["coverUrl": .string(cover), "hdCoverUrl": .string("")]), index: 0)
                XCTAssertEqual(item.image?.absoluteString, cover, "Keep list/mini-player images unchanged")
                XCTAssertEqual(item.playerImage?.absoluteString, "https://\(host)/folder/cover.png@large?token=keep%2Bthis#cover")
            }
        }
        let episode = NewsItem(raw: .object(["coverUrl": .string("https://image.xyzcdn.net/podcast@thumbnail"),
                                            "hdCoverUrl": .string("https://image.xyzcdn.net/episode@middle")]), index: 0)
        XCTAssertEqual(episode.playerImage?.absoluteString, "https://image.xyzcdn.net/episode@large", "Prefer the episode's own artwork")
        let encoded = NewsItem(raw: .object(["coverUrl": .string("https://image.xyzcdn.net/folder%2Fcover@thumbnail?token=a%2Bb")]), index: 0)
        XCTAssertEqual(encoded.playerImage?.absoluteString, "https://image.xyzcdn.net/folder%2Fcover@large?token=a%2Bb", "Preserve encoded paths and query values")
        for cover in ["https://example.com/cover@thumbnail", "https://image.xyzcdn.net/cover.png",
                      "https://image.xyzcdn.net/cover@custom", "https://image.xyzcdn.net/cover@thumbnail/original.png"] {
            let item = NewsItem(raw: .object(["coverUrl": .string(cover)]), index: 0)
            XCTAssertEqual(item.playerImage?.absoluteString, cover, "Do not rewrite other hosts, originals or unknown paths")
        }
        let insecure = NewsItem(raw: .object(["coverUrl": .string("http://image.xyzcdn.net/cover@thumbnail")]), index: 0)
        XCTAssertEqual(insecure.playerImage?.absoluteString, "https://image.xyzcdn.net/cover@large")
        let appleCover = "https://is1-ssl.mzstatic.com/image/thumb/Podcasts211/folder%2Fart.jpg/240x240bb.jpg?token=a%2Bb"
        let apple = NewsItem(raw: .object(["applePodcastEpisodeID": .string("101"), "coverUrl": .string(appleCover)]), index: 0)
        XCTAssertEqual(apple.image?.absoluteString, appleCover)
        XCTAssertEqual(apple.playerImage?.absoluteString, "https://is1-ssl.mzstatic.com/image/thumb/Podcasts211/folder%2Fart.jpg/1200x1200bb.jpg?token=a%2Bb")
        let otherHost = NewsItem(raw: .object(["applePodcastEpisodeID": .string("101"),
            "coverUrl": .string("https://example.com/image/thumb/art/240x240bb.jpg")]), index: 0)
        XCTAssertEqual(otherHost.playerImage, otherHost.image)
        let larger = NewsItem(raw: .object(["applePodcastEpisodeID": .string("101"),
            "coverUrl": .string("https://is1-ssl.mzstatic.com/image/thumb/art/1600x1600bb.jpg")]), index: 0)
        XCTAssertEqual(larger.playerImage, larger.image)
        XCTAssertNil(NewsItem(raw: .object(["coverUrl": .string("file:///cover.png")]), index: 0).playerImage)
        XCTAssertNil(NewsItem(raw: .object([:]), index: 0).playerImage)
    }
    @MainActor func testRSSMenuUsesTheCurrentSourceIconAndFallsBackUntilLoaded() throws {
        let url = try XCTUnwrap(URL(string: "https://example.org/icon.png"))
        var channel = Channel(.object(["id": .string("feed"), "isRss": .bool(true), "iconUrl": .string(url.absoluteString)]))
        let fallback = try XCTUnwrap(ChannelIcon.menuImage(for: channel))
        let logo = try XCTUnwrap(ChannelIcon.rssMenuImage(Image("InfoHubLogo"), scale: 3))
        let images = [url: logo]
        XCTAssertTrue(ChannelIcon.menuImage(for: channel, rssImages: images) === logo)
        XCTAssertEqual(logo.renderingMode, .alwaysOriginal)
        XCTAssertEqual(logo.size, CGSize(width: 20, height: 20))
        XCTAssertEqual(logo.cgImage?.width, 60)

        channel.raw["iconUrl"] = .string("https://example.org/replacement.png")
        XCTAssertTrue(ChannelIcon.menuImage(for: channel, rssImages: images) === fallback)
        channel.raw["iconUrl"] = .string("file:///invalid.png")
        XCTAssertNil(channel.rssIconURL)
        XCTAssertTrue(ChannelIcon.menuImage(for: channel, rssImages: images) === fallback)
    }

    @MainActor func testChannelMenuImageSizeAndRendering() throws {
        for code in Channel.codes.sorted() + ["custom-rss"] {
            let channel = Channel(.object(["channelCode": .string(code)]))
            let image = try XCTUnwrap(ChannelIcon.menuImage(for: channel), code)
            XCTAssertEqual(image.size, CGSize(width: 20, height: 20), code)
            XCTAssertEqual(image.scale, UIGraphicsImageRendererFormat.preferred().scale, "Keep display-resolution images: \(code)")
            let pixels = try XCTUnwrap(image.cgImage, code)
            XCTAssertEqual(pixels.width, Int(20 * image.scale), code)
            XCTAssertEqual(pixels.height, Int(20 * image.scale), code)
            let expectedMode = UIImage(named: channel.assetName)?.renderingMode ?? .alwaysTemplate
            XCTAssertEqual(image.renderingMode, expectedMode, "Keep brand colors and adaptive template icons: \(code)")
        }
    }
    func testLegalPresentationPreservesBundledTextAndSectionHeadings() throws {
        for (kind, sectionCount) in [("terms", 6), ("privacy", 7)] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: kind, withExtension: "txt"))
            let source = try String(contentsOf: url, encoding: .utf8)
            let paragraphs = LegalView.paragraphs(in: source)
            XCTAssertEqual(paragraphs.joined(separator: "\n\n"), source, "Presentation must not change agreement wording or lists")
            XCTAssertEqual(paragraphs.filter(LegalView.isSectionHeading).count, sectionCount)
            XCTAssertTrue(paragraphs.contains { $0.contains("zxchengb@163.com") })
        }
        XCTAssertFalse(LegalView.isSectionHeading("• 应用内反馈功能"))
        XCTAssertFalse(LegalView.isSectionHeading("1. 条款\n正文"))
    }
    @MainActor func testUpdateBadgeSurvivesDismissalAndClearsWhenCurrent() throws {
        let store = AppStore()
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Double(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
        let newer = JSON.object(["latestVersion": .string("9999.0"), "latestVersionCode": .number(9999), "isMandatory": .bool(true)])
        try store.applyUpdateInfo(newer, silent: true)
        XCTAssertEqual(store.availableUpdate?["latestVersion"].text, "9999.0")
        XCTAssertEqual(store.update?["isMandatory"].flag, true)
        store.update = nil
        XCTAssertNotNil(store.availableUpdate, "Dismissing the update dialog must not clear the version badge")
        XCTAssertThrowsError(try store.applyUpdateInfo(.object([:]), silent: true))
        XCTAssertNotNil(store.availableUpdate, "Invalid metadata must not hide a known update")
        try store.applyUpdateInfo(.object(["latestVersion": .string(current), "latestVersionCode": .number(build + 1)]), silent: true)
        XCTAssertNotNil(store.availableUpdate, "A newer build of the same version is still an update")
        try store.applyUpdateInfo(.object(["latestVersion": .string(current), "latestVersionCode": .number(build)]), silent: false)
        XCTAssertNil(store.availableUpdate)
        XCTAssertNil(store.update)
        XCTAssertEqual(store.message, "已是最新版本")
    }
    func testVerificationDigitsTypingEditingAndBackspace() {
        var digits = VerificationCodeDigits()
        var focus = 0
        for character in "123456" { focus = digits.insert(String(character), at: focus) }
        XCTAssertEqual(digits.values, ["1", "2", "3", "4", "5", "6"])
        XCTAssertEqual(focus, 5)
        XCTAssertEqual(digits.insert("9", at: 2), 3)
        XCTAssertEqual(digits.code, "129456")
        XCTAssertEqual(digits.delete(at: 3), 2)
        XCTAssertEqual(digits.values, ["1", "2", "9", "", "5", "6"])
        XCTAssertEqual(digits.delete(at: 3), 2)
        XCTAssertEqual(digits.values, ["1", "2", "", "", "5", "6"])
        XCTAssertEqual(digits.insert("34", at: 2), 4)
        XCTAssertEqual(digits.code, "123456")
        digits.setCode("")
        XCTAssertEqual(digits.delete(at: 0), 0)
        XCTAssertEqual(digits.insert("abc", at: 0), 0)
        XCTAssertEqual(digits.code, "")
    }
    func testVerificationDigitsWholeCodeAutofillAndPaste() {
        var digits = VerificationCodeDigits(code: "123")
        XCTAssertEqual(digits.insert("9 8-7 6a5 4", at: 4), 5)
        XCTAssertEqual(digits.values, ["9", "8", "7", "6", "5", "4"], "Whole-code autofill replaces all positions from any focused field")
        XCTAssertEqual(digits.insert("123456789", at: 5), 5)
        XCTAssertEqual(digits.code, "123456")
        digits.setCode("12")
        XCTAssertEqual(digits.insert("345", at: 2), 5)
        XCTAssertEqual(digits.values, ["1", "2", "3", "4", "5", ""])
    }
    @MainActor func testEmailLoginConsentAndNumericCode() async {
        let flow = EmailLoginFlow()
        flow.email = " preview@example.com "
        XCTAssertFalse(flow.canContinue(at: .now))
        var requests = 0
        let denied = await flow.sendCode { _ in requests += 1 }
        XCTAssertFalse(denied)
        XCTAssertEqual(requests, 0)
        flow.agreed = true
        XCTAssertTrue(flow.canContinue(at: .now))
        flow.code = "1a2-3 456789"
        XCTAssertEqual(flow.code, "123456")
        XCTAssertFalse(flow.canSignIn, "A code alone cannot bypass sending and consent")
        flow.email = "bad@"
        XCTAssertFalse(flow.canContinue(at: .now))
    }
    @MainActor func testEmailLoginSendResumeAndAddressSnapshot() async {
        let flow = EmailLoginFlow()
        let now = Date.now
        flow.email = " preview@example.com "; flow.agreed = true
        var requests = 0
        let sent = await flow.sendCode(at: now) { address in
            XCTAssertEqual(flow.operation, .sendCode)
            XCTAssertFalse(flow.canContinue(at: now))
            XCTAssertEqual(address, "preview@example.com")
            requests += 1
        }
        XCTAssertTrue(sent)
        XCTAssertEqual(flow.step, .code)
        XCTAssertEqual(flow.remaining(at: now.addingTimeInterval(0.5)), 60)
        flow.backToEmail()
        let resumed = await flow.sendCode(at: now.addingTimeInterval(2)) { _ in requests += 1 }
        XCTAssertTrue(resumed)
        XCTAssertEqual(requests, 1)
        flow.email = "different@example.com" // The destination is the successfully sent address, not mutable input.
        flow.code = "123456"
        let signedIn = await flow.signIn { address, code in
            XCTAssertEqual(address, "preview@example.com")
            XCTAssertEqual(code, "123456")
            XCTAssertEqual(flow.operation, .signIn)
            XCTAssertFalse(flow.canSignIn)
        }
        XCTAssertTrue(signedIn)
        XCTAssertFalse(flow.busy)
    }
    @MainActor func testEmailLoginSendFailureAndCooldown() async {
        let flow = EmailLoginFlow()
        let now = Date.now
        flow.email = "preview@example.com"; flow.agreed = true
        let failed = await flow.sendCode(at: now) { _ in throw APIError.message("send failed") }
        XCTAssertFalse(failed)
        XCTAssertEqual(flow.step, .email)
        XCTAssertNil(flow.sentAt)
        XCTAssertEqual(flow.error, "send failed")
        await flow.sendCode(at: now) { _ in }
        flow.backToEmail(); flow.email = "different@example.com"
        XCTAssertFalse(flow.canContinue(at: now.addingTimeInterval(59)))
        var requests = 0
        let denied = await flow.sendCode(at: now.addingTimeInterval(59)) { _ in requests += 1 }
        XCTAssertFalse(denied)
        XCTAssertEqual(requests, 0)
        let next = await flow.sendCode(at: now.addingTimeInterval(60)) { address in XCTAssertEqual(address, "different@example.com") }
        XCTAssertTrue(next)
        XCTAssertEqual(flow.sentEmail, "different@example.com")
    }
    @MainActor func testEmailLoginResendExpiryAndErrors() async {
        let flow = EmailLoginFlow()
        let now = Date.now
        flow.email = "preview@example.com"; flow.agreed = true
        await flow.sendCode(at: now) { _ in }
        flow.code = "123456"
        let failed = await flow.signIn { _, _ in throw APIError.message("wrong code") }
        XCTAssertFalse(failed)
        XCTAssertEqual(flow.step, .code)
        XCTAssertEqual(flow.error, "wrong code")
        XCTAssertEqual(flow.code, "123456")
        let resendFailed = await flow.sendCode(at: now.addingTimeInterval(60)) { _ in throw APIError.message("send failed") }
        XCTAssertFalse(resendFailed)
        XCTAssertEqual(flow.sentAt, now)
        XCTAssertEqual(flow.code, "123456")
        await flow.sendCode(at: now.addingTimeInterval(61)) { _ in }
        XCTAssertEqual(flow.code, "")
        XCTAssertNil(flow.error)
        flow.backToEmail()
        XCTAssertFalse(flow.canResume(at: now.addingTimeInterval(361)))
        var requests = 0
        await flow.sendCode(at: now.addingTimeInterval(361)) { _ in requests += 1 }
        XCTAssertEqual(requests, 1, "An expired code should trigger a fresh email, not a dead-end resume")
    }
    func testReleaseResourcesAreBundled() throws {
        let bundle = Bundle.main
        XCTAssertNotNil(UIImage(named: "InfoHubLogo", in: bundle, compatibleWith: nil), "Bundle the original logo for the login heading")
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool, false)
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "UIAppFonts") as? [String], ["Ionicons.ttf", "MartinaPlantijn-Light.ttf"])
        let arenaFont = try XCTUnwrap(UIFont(name: "MartinaPlantijn-Light", size: 24))
        XCTAssertEqual(arenaFont.fontName, "MartinaPlantijn-Light")
        XCTAssertNotNil(bundle.url(forResource: "Ionicons", withExtension: "ttf"))
        let url = try XCTUnwrap(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let privacy = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(privacy["NSPrivacyTracking"] as? Bool, false)
        let accessed = try XCTUnwrap(privacy["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(accessed.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategoryUserDefaults")
        XCTAssertEqual(accessed.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["CA92.1"])
    }
    func testNativeChannelAdditionsPreserveSubscriptionChoices() throws {
        let github = Channel(.object(["id": .number(20), "channelCode": .string("github"), "title": .string("GitHub"), "enable": .bool(false), "custom": .string("keep")]))
        let rss = Channel(.object(["id": .string("my-feed"), "isRss": .bool(true), "title": .string("Feed"), "rssUrl": .string("https://example.com/feed"), "enable": .bool(true)]))
        let future = Channel(.object(["id": .number(50), "channelCode": .string("future"), "title": .string("Future")]))
        let radar = Channel(.object(["id": .number(51), "channelCode": .string(CodexRadar.code), "title": .string("Codex Radar"), "enable": .bool(false)]))
        let remote = ["sina", "github", "artificialAnalysis", CodexRadar.code, "aiNews"].map { code in
            Channel(.object(["channelCode": .string(code), "title": .string(code),
                "isAppEnabled": .bool(code == "sina" || code == "github"),
                "isExtensionEnabled": .bool(code == CodexRadar.code), "isDefaultSubscribed": .bool(true)]))
        }
        let result = Channel.mobileCatalog(existing: [rss, github, future, radar], remote: remote)
        XCTAssertEqual(result.filter { $0.code == "github" }.count, 1)
        XCTAssertEqual(result.first { $0.code == "github" }?.raw, github.raw)
        XCTAssertEqual(result.filter { ["my-feed", "github", "future", "codexRadar"].contains($0.id) }.map(\.id), [rss.id, github.id, future.id, radar.id])
        XCTAssertEqual(result.first?.code, "featured")
        XCTAssertTrue(try XCTUnwrap(result.first { $0.code == "artificialAnalysis" }).enabled)
        XCTAssertTrue(radar.supported)
        XCTAssertTrue(radar.visibleInMobile)
        XCTAssertNotNil(UIImage(named: radar.assetName))
        XCTAssertEqual(result.first { $0.code == CodexRadar.code }, radar)
        XCTAssertTrue(try XCTUnwrap(Channel.mobileCatalog(existing: [], remote: remote).first { $0.code == CodexRadar.code }).enabled)
        XCTAssertFalse(result.contains { $0.code == "aiNews" })
        XCTAssertEqual(Channel.mobileCatalog(existing: result, remote: remote), result, "Refreshing must not duplicate channels or reset opt-outs")
    }

    @MainActor func testCodexRadarKeepsSevenEffortsInOneRow() throws {
        let store = AppStore()
        let defaults = UserDefaults.standard
        let originalSize = defaults.object(forKey: "native.readingSize")
        defer { defaults.set(originalSize, forKey: "native.readingSize") }
        let efforts = ["low", "medium", "high", "xhigh", "max", "ultra", "persistent"]
        let points = efforts.enumerated().map { index, effort in
            JSON.object(["model": .string("gpt-6.3-astra"), "effort": .string(effort),
                         "iq": .number(Double(130 + index)), "price_kind": .string("estimated"),
                         "average_price_usd": .number(index == 0 ? 0.002727 : 4.14), "average_minutes": .number(23.3)])
        }
        func render(_ columns: Int, width: CGFloat) throws -> UIImage {
            let payload = JSON.object(["comprehensive_points": .array(Array(points.prefix(columns)))])
            store.applyChannelResult(.success(payload), code: CodexRadar.code)
            XCTAssertEqual(store.codexRadar?.efforts, Array(efforts.prefix(columns)))
            let renderer = ImageRenderer(content: CodexRadarContent().environment(store).frame(width: width))
            renderer.scale = 2
            return try XCTUnwrap(renderer.uiImage)
        }

        for size in ["small", "system", "large"] {
            store.readingSize = size
            for width in [CGFloat(320), 375, 440] {
                let single = try render(1, width: width)
                let seven = try render(7, width: width)
                XCTAssertGreaterThan(seven.size.height, 100)
                XCTAssertEqual(seven.size.width, width, accuracy: 0.5)
                // Narrow columns may scale down the metadata, but must never add another row.
                XCTAssertLessThanOrEqual(seven.size.height, single.size.height + 1, "Efforts wrapped at \(width) pt, \(size)")
            }
        }
    }
    @MainActor func testCodexRadarGroupsEffortsAndKeepsLastValidBenchmark() throws {
        let payload = try JSONDecoder().decode(JSON.self, from: Data(#"""
        {
          "source_updated_at": "2026-12-03T22:56:33.704167+00:00",
          "comprehensive_points": [
            {"model":"gpt-6.2-sol","effort":"HIGH","iq":128.4,"average_price_usd":0,"average_minutes":1.25},
            {"model":"gpt-6.2-sol","effort":"high","iq":99},
            {"model":"gpt-6.2-sol","effort":" low ","iq":"106.3","price_kind":"estimated","average_price_usd":0.08,"average_minutes":-1},
            {"model":"gpt-6.2-astra","effort":"preview","iq":148,"average_minutes":0},
            {"model":"invalid","effort":"high","iq":"nan"},
            {"model":"invalid","effort":"low","iq":true}
          ]
        }
        """#.utf8))
        let store = AppStore()
        store.applyChannelResult(.success(payload), code: CodexRadar.code)
        let benchmark = try XCTUnwrap(store.codexRadar)
        XCTAssertEqual(benchmark.models.map(\.title), ["GPT-6.2 Sol", "GPT-6.2 Astra"])
        XCTAssertEqual(benchmark.highlights.map(\.point.score), [148, 128.4])
        XCTAssertEqual(benchmark.highlights.map(\.effort), ["preview", "high"])
        XCTAssertEqual(benchmark.efforts, ["low", "high", "preview"])
        XCTAssertEqual(benchmark.models.first?.pointsByEffort["high"]?.score, 128.4)
        XCTAssertEqual(benchmark.models.first?.pointsByEffort["high"]?.averagePriceUsd, 0)
        XCTAssertEqual(benchmark.models.last?.pointsByEffort["preview"]?.averageMinutes, 0)
        XCTAssertTrue(benchmark.models.first?.pointsByEffort["low"]?.isPriceEstimated == true)
        XCTAssertNil(benchmark.models.first?.pointsByEffort["low"]?.averageMinutes)
        XCTAssertNil(benchmark.models.last?.pointsByEffort["low"])
        XCTAssertNotNil(benchmark.updatedAt)

        store.applyChannelResult(.success(.object([:])), code: CodexRadar.code)
        XCTAssertEqual(store.news[CodexRadar.code], payload)
        XCTAssertEqual(store.codexRadar?.models.map(\.id), benchmark.models.map(\.id))
        XCTAssertNotNil(store.channelErrors[CodexRadar.code])
    }
    @MainActor func testApplePodcastsNormalizesEpisodesAndKeepsLastGoodChart() throws {
        func episode(id: String, rank: Int, url: String, media: String, duration: JSON) -> JSON {
            .object(["rank": .number(Double(rank)), "id": .string(id), "title": .string(" 测试单集 "),
                     "showTitle": .string("测试节目"), "url": .string(url), "mediaUrl": .string(media),
                     "artworkUrl": .string("https://is1-ssl.mzstatic.com/art.jpg"),
                     "durationSeconds": duration, "releaseDate": .string("2026-11-20T12:00:00Z")])
        }
        let appleURL = "https://podcasts.apple.com/cn/podcast/id100"
        let first = episode(id: "101", rank: 1, url: "\(appleURL)?i=101", media: "https://audio.example.com/item.mp3", duration: .number(2400))
        let second = episode(id: "102", rank: 2, url: "\(appleURL)?i=102", media: "https://127.0.0.1/item.mp3", duration: .null)
        let wrongEpisode = episode(id: "103", rank: 3, url: "\(appleURL)?i=102", media: "", duration: .null)
        let payload = JSON.object(["episodes": .array([first, first, wrongEpisode, second])])

        let items = ApplePodcasts.episodes(in: payload)
        XCTAssertEqual(items.map(\.id), ["apple-podcasts:101", "apple-podcasts:102"])
        let playable = try XCTUnwrap(items.first)
        XCTAssertEqual(playable.title, "测试单集")
        XCTAssertEqual(playable.raw["author"].text, "测试节目")
        XCTAssertEqual(playable.audio?.host, "audio.example.com")
        XCTAssertEqual(playable.raw["duration"].number, 2400)
        XCTAssertEqual(playable.image?.host, "is1-ssl.mzstatic.com")
        XCTAssertNotNil(playable.publicationDate)
        XCTAssertNil(items.last?.audio)
        XCTAssertNotNil(items.last?.url)
        XCTAssertEqual(ApplePodcasts.episodes(in: .object(["episodes": .array([second, first])])).last?.id, playable.id)

        let store = AppStore()
        store.applyChannelResult(.success(payload), code: ApplePodcasts.code)
        store.applyChannelResult(.success(.object(["episodes": .array([wrongEpisode])])), code: ApplePodcasts.code)
        XCTAssertEqual(store.news[ApplePodcasts.code], payload)
        XCTAssertNotNil(store.channelErrors[ApplePodcasts.code])
    }

    func testApplePodcastsReleaseLabelUsesLocalCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 1)))
        func date(_ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: 23)))
        }
        XCTAssertEqual(ApplePodcasts.releaseLabel(for: try date(9), now: now, calendar: calendar), "今天")
        XCTAssertEqual(ApplePodcasts.releaseLabel(for: try date(8), now: now, calendar: calendar), "昨天")
        XCTAssertEqual(ApplePodcasts.releaseLabel(for: try date(7), now: now, calendar: calendar), "2天前")
        XCTAssertEqual(ApplePodcasts.releaseLabel(for: try date(2), now: now, calendar: calendar), "3月2日")
        let lastYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 31)))
        XCTAssertEqual(ApplePodcasts.releaseLabel(for: lastYear, now: now, calendar: calendar), "2025年12月31日")
    }

    func testMetalsChannelKeepsExistingSubscriptions() throws {
        let channel = Channel(.object(["channelCode": .string("preciousMetals"), "id": .number(21),
            "isAppEnabled": .bool(false), "isExtensionEnabled": .bool(true), "isDefaultSubscribed": .bool(true)]))
        let catalog = Channel.mobileCatalog(existing: [], remote: [channel])
        var row = try XCTUnwrap(catalog.first { $0.code == "preciousMetals" })
        XCTAssertTrue(row.enabled)
        XCTAssertTrue(row.availableInOverview)
        XCTAssertNotNil(UIImage(named: row.assetName))
        row.enabled = false
        row.raw["unknown"] = .string("preserve")
        XCTAssertEqual(Channel.mobileCatalog(existing: [row], remote: [channel]).filter { $0.code == row.code }, [row])
    }

    func testMetalsRangesAndSharedTimeline() throws {
        let payload = try JSONDecoder().decode(JSON.self, from: Data(#"""
        {
          "goldUsdOz":{"prices":{"2026-12-10":11,"2026-11-11":10,"2026-11-10":8,"2026-05-01":7,
            "2026-02-30":17,"2026-12-08":0,"2026-12-07":"1","2026-12-06":-1,"2024-02-29":6},
            "sourceUrl":"https://finance.sina.com.cn/futures/quotes/XAU.shtml"},
          "goldCnyGram":{"prices":{"2026-12-08":80,"2026-12-09":90}},
          "silverCnyGram":{"prices":{"2026-12-08":1,"2026-12-09":1},"sourceUrl":"https://www.sge.com.cn.evil.invalid/"}
        }
        """#.utf8))
        let ranges = try PreciousMetals.snapshots(payload, for: .month)
        let month = try XCTUnwrap(ranges[.month])
        let gold = month.markets[0].series[0]
        XCTAssertEqual(gold.quotes.count, 2)
        XCTAssertEqual(gold.stats, ["11.00", "10.00", "10.50"])
        XCTAssertEqual(gold.change(11), 10, accuracy: 0.001)
        XCTAssertNotNil(gold.source)
        XCTAssertEqual(ranges[.halfYear]?.markets[0].series[0].quotes.count, 3)
        XCTAssertEqual(ranges[.year]?.markets[0].series[0].quotes.count, 4)
        XCTAssertNil(ranges[.all])
        let all = try XCTUnwrap(PreciousMetals.snapshots(payload, for: .all)[.all])
        XCTAssertEqual(all.timeline.first?.stamp, "2024-02-29")
        let shanghai = month.markets[1]
        XCTAssertEqual(shanghai.series[1].stats, ["1.000", "1.000", "1.000"])
        XCTAssertNil(shanghai.series[1].source)
        XCTAssertEqual(shanghai.ratio(at: try XCTUnwrap(shanghai.latest)), 90)
        XCTAssertNil(shanghai.ratio(at: month.nearestTick(to: 1)))
        for tick in month.timeline { XCTAssertEqual(month.nearestTick(to: month.x(tick)), tick) }
        XCTAssertThrowsError(try PreciousMetals.snapshots(.object([:]), for: .month))
    }

    func testMetalsUseLatestFetchTimeOnlyFromDisplayedSeries() throws {
        var payload = try JSONDecoder().decode(JSON.self, from: Data(#"""
        {
          "goldUsdOz":{"fetchedAt":"2026-12-14T07:29:01Z","prices":{"2026-12-10":11,"2026-12-11":12}},
          "silverUsdOz":{"fetchedAt":"2026-12-14T07:31:02.345Z","prices":{"2026-08-10":1,"2026-08-11":2}},
          "goldCnyGram":{"fetchedAt":"2026-12-14T07:40:00Z","prices":{}}
        }
        """#.utf8))
        let ranges = try PreciousMetals.snapshots(payload, for: .month)
        XCTAssertEqual(ranges[.month]?.fetchedAt, newsDate("2026-12-14T07:29:01Z"))
        XCTAssertEqual(ranges[.year]?.fetchedAt, newsDate("2026-12-14T07:31:02.345Z"))
        payload["goldUsdOz"]["fetchedAt"] = .string("invalid")
        XCTAssertNil(try PreciousMetals.snapshots(payload, for: .month)[.month]?.fetchedAt)
    }

    func testMetalsRejectUnplottablePercentages() {
        let payload = JSON.object(["goldUsdOz": .object(["prices": .object([
            "2026-12-10": .number(1e-200), "2026-12-11": .number(1e200)
        ])])])
        XCTAssertThrowsError(try PreciousMetals.snapshots(payload, for: .month))
    }

    func testIntradayMetalsUseOnlyMatchingMinutesAndSymbols() throws {
        var payload = try JSONDecoder().decode(JSON.self, from: Data(#"""
        {"date":"2026-12-14","timeZone":"Asia/Shanghai","series":{
          "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-11T23:59":50,"2026-12-12T00:00":10,"2026-12-12T00:01":11,"2026-12-12T01:00":12,"2026-12-15T00:00":14}},
          "silverUsdOz":{"symbol":"XAG","prices":{"2026-12-12T00:00":1,"2026-12-12T01:00":2}},
          "goldCnyGram":{"symbol":"XAU","prices":{"2026-12-12T00:00":100}},
          "silverCnyGram":{"symbol":"Ag(T+D)","prices":{"2026-12-12T00:00":10.343}}
        }}
        """#.utf8))
        payload["series"]["goldUsdOz"]["fetchedAt"] = .string("2026-12-14T07:35:00Z")
        payload["series"]["goldCnyGram"]["fetchedAt"] = .string("2026-12-14T07:44:00Z")
        let day = try XCTUnwrap(PreciousMetals.snapshots(payload, for: .day)[.day])
        XCTAssertTrue(day.showsPreviousSession)
        XCTAssertEqual(day.fetchedAt, newsDate("2026-12-14T07:35:00Z"))
        XCTAssertEqual(day.timeline.count, 3)
        XCTAssertEqual(day.markets[0].latest?.display, "12/12 01:00")
        XCTAssertEqual(day.markets[1].latest?.display, "12/12 00:00")
        XCTAssertEqual(day.markets[0].ratio(at: day.timeline[0]), 10)
        XCTAssertNil(day.markets[0].ratio(at: day.timeline[1]))
        XCTAssertTrue(day.markets[1].series[0].quotes.isEmpty)
        XCTAssertEqual(day.markets[1].axis.y(0), 0.5, accuracy: 0.001)
        XCTAssertLessThan(day.x(day.timeline[1]), 0.03)
        payload["timeZone"] = .string("UTC")
        XCTAssertThrowsError(try PreciousMetals.snapshots(payload, for: .day))
    }

    @MainActor func testMetalsPublicRequestsAndRefreshRecovery() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProfileFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel(); ProfileFixtureProtocol.handler = nil }
        let api = API(baseURL: try XCTUnwrap(URL(string: "https://profile.invalid/api")), session: session)
        let feed = MetalsFeed()
        ProfileFixtureProtocol.handler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertEqual(request.url?.path, "/api/news/precious-metals")
            return (200, #"{"goldUsdOz":{"prices":{"2026-12-09":100,"2026-12-10":110}}}"#, 0)
        }
        await feed.refresh(using: api)
        feed.period = .halfYear
        XCTAssertNotNil(feed.snapshot)
        feed.period = .day
        XCTAssertNil(feed.snapshot)
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/news/precious-metals/intraday")
            return (200, #"{"date":"2026-12-10","timeZone":"Asia/Shanghai","series":{"goldUsdOz":{"symbol":"XAU","prices":{"2026-12-10T10:30":10}}}}"#, 0)
        }
        await feed.refresh(using: api)
        let id = try XCTUnwrap(feed.snapshot?.id)
        ProfileFixtureProtocol.handler = { _ in (503, "", 0) }
        await feed.refresh(using: api)
        XCTAssertTrue(feed.failed)
        XCTAssertEqual(feed.snapshot?.id, id)
        feed.period = .all
        XCTAssertFalse(feed.failed)
        ProfileFixtureProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/news/precious-metals/history")
            return (200, #"{"goldUsdOz":{"prices":{"2009-01-01":10,"2026-12-10":110}}}"#, 0)
        }
        await feed.refresh(using: api)
        XCTAssertEqual(feed.snapshot?.timeline.first?.stamp, "2009-01-01")
    }

    func testPolymarketAdoptsExtensionCatalogWithoutOverwritingOptOut() throws {
        let remote = Channel(.object(["channelCode": .string("polymarket"), "id": .number(20),
            "isAppEnabled": .bool(false), "isExtensionEnabled": .bool(true), "isDefaultSubscribed": .bool(true)]))
        let catalog = Channel.mobileCatalog(existing: [], remote: [remote])
        var market = try XCTUnwrap(catalog.first { $0.code == Polymarket.code })
        XCTAssertTrue(market.enabled)
        XCTAssertTrue(market.availableInOverview)
        XCTAssertNotNil(UIImage(named: market.assetName))
        market.enabled = false
        market.raw["unknown"] = .string("preserve")
        let merged = Channel.mobileCatalog(existing: [market], remote: [remote])
        XCTAssertEqual(merged.filter { $0.code == Polymarket.code }, [market])
    }

    func testPolymarketValidatesEventsAndPreservesZeroValues() throws {
        let data = Data(#"""
        {"events":[
          {"title":"Bad link","slug":"../../other","outcomes":[{"label":"Yes","probability":1}]},
          {"title":" Launch? ","slug":"launch","volume24hUsd":0,"categories":["science","tech"],
           "iconUrl":"https://zchengb.top/polymarket/media/space%20mission.png",
           "outcomes":[{"label":"Yes","probability":0,"volume24hUsd":-1},{"label":"Unknown","probability":"1"},
              {"label":"No","probability":1,"volume24hUsd":0,"iconUrl":"https://zchengb.top/polymarket/media/../bad.jpg"}]},
          {"title":"New","slug":"new","categories":["unknown"],"iconUrl":"https://another.invalid/polymarket/media/a.jpg",
           "outcomes":[{"label":"A","probability":0.5},{"label":"B","probability":0.5}]}
        ],"fetchedAt":"2026-12-12T13:00:11.868416Z","nextCursor":"xy_0-=="}
        """#.utf8)
        var raw = try JSONDecoder().decode(JSON.self, from: data)
        let page = try Polymarket(payload: raw, category: .all)
        XCTAssertNotNil(page.fetchedAt)
        XCTAssertEqual(page.events.map(\.id), ["launch", "new"])
        let event = try XCTUnwrap(page.events.first)
        XCTAssertEqual(event.article.title, "Launch?")
        XCTAssertEqual(event.article.url?.absoluteString, Polymarket.home + "event/launch")
        XCTAssertNotNil(event.icon)
        XCTAssertEqual(event.volume, 0)
        XCTAssertEqual(event.outcomes.map(\.label), ["是", "否"])
        XCTAssertEqual(event.outcomes.map(\.probability), [0, 1])
        XCTAssertEqual(event.outcomes.map(\.volume), [nil, 0])
        XCTAssertNil(event.outcomes.last?.icon)
        XCTAssertEqual(event.leader, 1)
        XCTAssertEqual(page.events.last?.leader, 0)
        XCTAssertNil(page.events.last?.volume)
        XCTAssertNil(page.events.last?.icon)
        XCTAssertEqual(try Polymarket(payload: raw, category: .science).events.map(\.id), ["launch"])
        XCTAssertEqual(try Polymarket(payload: raw, category: .other).events.map(\.id), ["new"])
        XCTAssertTrue(try Polymarket(payload: raw, category: .sports).events.isEmpty)
        raw["nextCursor"] = .string("../invalid")
        XCTAssertThrowsError(try Polymarket(payload: raw, category: .all))
        raw["nextCursor"] = .null
        raw["events"] = .array([.null])
        XCTAssertThrowsError(try Polymarket(payload: raw, category: .all))
        raw["events"] = .array([])
        XCTAssertTrue(try Polymarket(payload: raw, category: .all).events.isEmpty)
    }

    @MainActor func testPolymarketPagingRetryAndCategoryChanges() async throws {
        let suite = "Polymarket-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ProfileFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            ProfileFixtureProtocol.handler = nil
            defaults.removePersistentDomain(forName: suite)
        }
        let api = API(baseURL: try XCTUnwrap(URL(string: "https://profile.invalid/api")), session: session)
        let feed = PolymarketFeed(api: api, defaults: defaults)
        let first = #"{"slug":"one","title":"One","outcomes":[{"label":"Yes","probability":0.6}]}"#
        let second = #"{"slug":"two","title":"Two","categories":["tech"],"outcomes":[{"label":"No","probability":0.2}]}"#
        ProfileFixtureProtocol.handler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertFalse(request.httpShouldHandleCookies)
            switch request.url?.path {
            case "/polymarket/api/events": return (200, #"{"events":[\#(first),\#(first)],"nextCursor":"A"}"#, 0)
            case "/polymarket/api/events/all/A": return (200, #"{"events":[\#(first),\#(second)],"nextCursor":"B"}"#, 0)
            case "/polymarket/api/events/all/B": return (200, #"{"events":[],"nextCursor":"A"}"#, 0)
            default: XCTFail("Unexpected feed request"); return (400, "", 0)
            }
        }
        await feed.refresh()
        XCTAssertEqual(feed.events.map(\.id), ["one"])
        await feed.loadMore()
        XCTAssertEqual(feed.events.map(\.id), ["one", "two"])
        await feed.loadMore()
        XCTAssertEqual(feed.failure, .more)
        XCTAssertNil(feed.automaticCursor)
        XCTAssertEqual(feed.nextCursor, "B")
        ProfileFixtureProtocol.handler = { _ in (503, "", 0) }
        await feed.refresh()
        XCTAssertEqual(feed.failure, .refresh)
        XCTAssertEqual(feed.events.map(\.id), ["one", "two"])
        let started = expectation(description: "The previous category is still loading")
        ProfileFixtureProtocol.handler = { request in
            if request.url?.path == "/polymarket/api/events/tech" { return (200, #"{"events":[\#(second)]}"#, 0) }
            started.fulfill()
            return (200, #"{"events":[\#(first)]}"#, 0.1)
        }
        let pending = Task { await feed.refresh() }
        await fulfillment(of: [started], timeout: 2)
        XCTAssertEqual(feed.loading, .refresh)
        XCTAssertNil(feed.automaticCursor)
        feed.select(.tech)
        XCTAssertNil(feed.loading)
        XCTAssertTrue(feed.hasLoadedCategory)
        XCTAssertFalse(feed.loaded)
        XCTAssertTrue(feed.events.isEmpty)
        await feed.refresh()
        await pending.value
        XCTAssertEqual(feed.events.map(\.id), ["two"])
        XCTAssertNil(feed.failure)
        XCTAssertNil(feed.nextCursor)
        XCTAssertEqual(PolymarketFeed(api: api, defaults: defaults).category, .tech)

        ProfileFixtureProtocol.handler = { request in
            switch request.url?.lastPathComponent {
            case "tech": return (200, #"{"events":[],"nextCursor":"A"}"#, 0)
            case "A": return (200, #"{"events":[],"nextCursor":"B"}"#, 0)
            case "B": return (200, #"{"events":[],"nextCursor":"C"}"#, 0)
            case "C": return (200, #"{"events":[\#(second)]}"#, 0)
            default: XCTFail("Unexpected cursor"); return (400, "", 0)
            }
        }
        await feed.refresh()
        XCTAssertEqual(feed.automaticCursor, "A")
        await feed.loadMore()
        await feed.loadMore()
        XCTAssertNil(feed.automaticCursor)
        XCTAssertEqual(feed.nextCursor, "C", "After three empty pages manual loading must remain available")
        await feed.loadMore()
        XCTAssertEqual(feed.events.map(\.id), ["two"])
    }

    func testApplePodcastsUsesPublishedCatalogAndPreservesOptOut() throws {
        let remote = Channel(.object(["channelCode": .string(ApplePodcasts.code), "title": .string("Apple Podcasts"),
            "isAppEnabled": .bool(false), "isExtensionEnabled": .bool(true), "isDefaultSubscribed": .bool(true)]))
        let added = try XCTUnwrap(Channel.mobileCatalog(existing: [], remote: [remote]).first { $0.code == ApplePodcasts.code })
        XCTAssertTrue(added.enabled)
        XCTAssertEqual(added.title, "Apple Podcasts")
        XCTAssertNotNil(UIImage(named: added.assetName))
        var disabled = added
        disabled.enabled = false
        XCTAssertEqual(Channel.mobileCatalog(existing: [disabled], remote: [remote]).filter { $0.code == ApplePodcasts.code }, [disabled])
    }

    func testNewChannelPayloadsAndSafeModelLinks() throws {
        let github = try JSONDecoder().decode(JSON.self, from: Data(#"{"daily":{"items":[{"title":"owner/repo","link":"https://github.com/owner/repo","rankNum":"1","properties":{"stars":"1,234","starsSince":"321 stars today","description":"Actual description"}},{"title":"bad","link":"javascript:alert(1)"}]},"weekly":{"items":[{"title":"owner/week","link":"https://github.com/owner/week"}]},"monthly":{"items":[]}}"#.utf8))
        XCTAssertEqual(GithubPeriod.daily.items(in: github).count, 1)
        XCTAssertEqual(GithubPeriod.weekly.items(in: github).first?.title, "owner/week")
        XCTAssertTrue(GithubPeriod.monthly.items(in: github).isEmpty)
        let analysis = try JSONDecoder().decode(JSON.self, from: Data(##"{"charts":[{"key":"intelligence","points":[{"label":"Real model","value":57.6,"details_url":"/models/real","color":"#7F4BF3"},{"label":"Real model","value":1},{"label":"Bad","value":"NaN"},{"label":"No value"},{"label":"Unsafe","value":10,"details_url":"javascript:alert(1)"}]},{"key":"speed","points":[{"label":"Fast","value":226.6}]},{"key":"cost","points":[{"label":"Cheap","value":0.133}]},{"key":"unknown","points":[{"label":"Other","value":1}]}]}"##.utf8))
        let charts = AnalysisChart.charts(in: analysis)
        XCTAssertEqual(charts.map(\.id), ["intelligence", "speed", "cost"])
        XCTAssertEqual(charts[0].points.count, 2)
        XCTAssertEqual(charts[0].points.first?.detailsURL?.absoluteString, "https://artificialanalysis.ai/models/real")
        XCTAssertNil(charts[0].points.last?.detailsURL)
        XCTAssertEqual(charts[0].formatted(57.6), "57.6")
        XCTAssertEqual(charts[1].formatted(226.6), "227")
        XCTAssertEqual(charts[2].formatted(0.133), "$0.133")
    }
    @MainActor func testNewsFailureIsScopedAndValidEmptyListsRecover() {
        let store = AppStore()
        let ordinary = Channel.codes.subtracting(["featured", "github", "artificialAnalysis",
            ApplePodcasts.code, CodexRadar.code, PreciousMetals.code, Polymarket.code])
        let previous: JSON = .array([.object(["title": .string("saved")])])
        store.news = .object(["sina": previous, "github": previous])
        store.applyNormalNewsResult(.failure(URLError(.notConnectedToInternet)))
        XCTAssertNil(store.error)
        XCTAssertEqual(Set(store.channelErrors.keys), ordinary)
        XCTAssertEqual(store.news["sina"], previous)
        store.applyNormalNewsResult(.success(.object(["sina": .array([.null]), "zhihu": .array([]), "github": .null])))
        XCTAssertNotNil(store.channelErrors["sina"])
        XCTAssertNil(store.channelErrors["zhihu"])
        XCTAssertNotNil(store.channelErrors["stock"])
        XCTAssertEqual(store.news["sina"], previous)
        XCTAssertEqual(store.news["github"], previous)
        store.applyNormalNewsResult(.success(.object(Dictionary(uniqueKeysWithValues: ordinary.map { ($0, .array([])) }))))
        XCTAssertTrue(store.channelErrors.isEmpty)
        XCTAssertEqual(store.news["sina"], .array([]))
    }

    @MainActor func testRSSFailureKeepsSavedFeedAndRecoversIndependently() {
        let store = AppStore()
        func channel(_ url: String) -> Channel {
            Channel(.object(["isRss": .bool(true), "rssUrl": .string(url)]))
        }
        let a = channel("https://example.org/a"), b = channel("https://example.org/b")
        let urls = Set([a.rssURL, b.rssURL])
        let saved: JSON = .object(["rssUrl": .string(a.rssURL), "items": .array([.object(["title": .string("saved")])])])
        let empty: JSON = .object(["rssUrl": .string(b.rssURL), "items": .array([])])
        store.rss = .object([a.rssURL: saved])
        store.applyRSSResponse(nil, requested: urls)
        XCTAssertTrue(store.hasFeedError(a) && store.hasFeedError(b))
        var failed = saved
        failed["error"] = .bool(true)
        failed["items"] = .array([])
        store.applyRSSResponse(.array([failed, empty]), requested: urls)
        XCTAssertTrue(store.hasFeedError(a))
        XCTAssertFalse(store.hasFeedError(b))
        XCTAssertEqual(store.items(for: a).first?.title, "saved")
        store.applyRSSResponse(.array([saved]), requested: urls)
        XCTAssertFalse(store.hasFeedError(a))
        XCTAssertTrue(store.hasFeedError(b))
        XCTAssertNil(store.error)
    }

    @MainActor func testSpecialChannelFailuresKeepLastSuccessfulData() throws {
        let store = AppStore()
        store.news = .object(["sina": .array([.string("unchanged")])])
        let github = try JSONDecoder().decode(JSON.self, from: Data(#"{"daily":{"items":[{"title":"owner/day","link":"https://github.com/owner/day"}]},"weekly":{"items":[{"title":"owner/week","link":"https://github.com/owner/week"}]},"monthly":{"items":[{"title":"owner/month","link":"https://github.com/owner/month"}]}}"#.utf8))
        store.applyChannelResult(.success(github), code: "github")
        XCTAssertNil(store.channelErrors["github"])
        store.applyChannelResult(.failure(APIError.message("offline")), code: "github")
        XCTAssertEqual(store.news["github"], github)
        XCTAssertEqual(store.channelErrors["github"], "offline")
        var partial = github; partial["weekly"] = .object(["items": .array([]), "errorMessage": .string("retry")])
        store.applyChannelResult(.success(partial), code: "github")
        XCTAssertEqual(store.news["github"]["weekly"], github["weekly"])
        XCTAssertEqual(store.failedGithubPeriods, [.weekly])
        XCTAssertNotNil(store.channelErrors["github"])
        let analysis = try JSONDecoder().decode(JSON.self, from: Data(#"{"charts":[{"key":"intelligence","points":[{"label":"Model","value":42}]}]}"#.utf8))
        store.applyChannelResult(.success(analysis), code: "artificialAnalysis")
        store.applyChannelResult(.success(.object([:])), code: "artificialAnalysis")
        XCTAssertEqual(store.news["artificialAnalysis"], analysis)
        XCTAssertEqual(store.analysis.models.map(\.id), ["Model"])
        XCTAssertEqual(store.news["sina"], .array([.string("unchanged")]))
        XCTAssertNotNil(store.channelErrors["artificialAnalysis"])
    }
    func testAnalysisJoinsVariantsAcrossRankingsAndKeepsMissingReadings() throws {
        let payload = try JSONDecoder().decode(JSON.self, from: Data(#"""
        {"charts":[
          {"key":"cost","points":[
            {"label":"GPT (low)","value":0,"details_url":"/models/gpt"},
            {"label":"GPT (high)","value":0.25,"details_url":"/models/gpt"},
            {"label":"Only price","value":1.25}]},
          {"key":"intelligence","points":[
            {"label":"GPT (low)","value":30},{"label":"Unpriced","value":60},
            {"label":"GPT (high)","value":60},{"label":"GPT (high)","value":2}]},
          {"key":"speed","points":[
            {"label":"GPT (high)","value":"invalid"},{"label":"GPT (low)","value":180.8},
            {"label":"Unpriced","value":90.4},{"label":"Only speed","value":0}]}
        ]}
        """#.utf8))
        let benchmark = AnalysisBenchmark(charts: AnalysisChart.charts(in: payload))
        let all = benchmark.models
        XCTAssertEqual(all.map(\.id), ["Unpriced", "GPT (high)", "GPT (low)", "Only speed", "Only price"])
        XCTAssertEqual(all[1].readings[.intelligence]?.rank, 1)
        XCTAssertEqual(all[2].readings[.intelligence]?.rank, 3)
        XCTAssertEqual(all[1].readings[.cost]?.rank, 2)
        XCTAssertEqual(all[1].readings[.cost]?.formatted, "$0.250")
        XCTAssertEqual(all[1].detailsURL, all[2].detailsURL)
        XCTAssertNotNil(all[1].detailsURL)
        XCTAssertNil(all[1].readings[.speed])
        XCTAssertEqual(all[2].readings[.speed]?.formatted, "181")
        XCTAssertEqual(all[2].readings[.cost]?.fraction, 0)
        XCTAssertEqual(all[0].readings[.speed]?.fraction, 0.5)
        XCTAssertEqual(benchmark.plot?.marks.map(\.id), ["GPT (high)", "GPT (low)"])
        XCTAssertTrue(benchmark.budgets.contains(0.25))
        let within = all.filter { $0.fits(budget: 0.25) }
        XCTAssertEqual(within.map(\.id), ["GPT (high)", "GPT (low)"])
        XCTAssertEqual(within.first?.readings[.cost]?.fraction, 0.2)
        XCTAssertEqual(all.filter { $0.fits(budget: nil) }.count, 5)
        XCTAssertNil(AnalysisBenchmark(charts: [try XCTUnwrap(benchmark.intelligence)]).plot)
    }

    func testAnalysisPlotScalesToLiveCostsAndSeparatesIdenticalPoints() throws {
        let scores = (0..<5).map { AnalysisChart.Point(label: "M\($0)", value: 64, detailsURL: nil, color: "") }
        for price in [0.0, 0.685, 26.54] {
            let prices = scores.map { AnalysisChart.Point(label: $0.label, value: price, detailsURL: nil, color: "") }
            let benchmark = AnalysisBenchmark(charts: [.init(id: "intelligence", points: scores), .init(id: "cost", points: prices)])
            let plot = try XCTUnwrap(benchmark.plot)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(plot.costTicks.last), price)
            XCTAssertTrue(plot.marks.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
            XCTAssertEqual(benchmark.models.first?.readings[.cost]?.fraction, price == 0 ? 0 : 1)
            let positions = plot.positions(in: CGSize(width: 245, height: 268))
            XCTAssertEqual(positions.count, 5)
            for (index, mark) in positions.enumerated() {
                XCTAssertEqual(mark.anchor, positions[0].anchor)
                for other in positions.prefix(index) {
                    XCTAssertGreaterThan(hypot(mark.center.x - other.center.x, mark.center.y - other.center.y), 36)
                }
            }
        }
    }

    func testAnalysisMonochromeColorsAdaptToDarkMode() {
        for source in ["#000000", "#202020", "#404040"] { XCTAssertEqual(analysisColor(source), .primary) }
        XCTAssertEqual(analysisColor("#7F4BF3"), Color(red: 127.0 / 255, green: 75.0 / 255, blue: 243.0 / 255))
        XCTAssertEqual(analysisColor("invalid"), .purple)
    }
    @MainActor func testAnalysisProviderLogosMatchExtensionAndAreBundled() {
        for (label, asset) in [("Claude Opus 5.5 (max)", "arena-anthropic"), ("GPT-6 Astra (max)", "arena-openai"),
                               ("Gemini 4 Argon (high)", "arena-google"), ("DeepSeek V4.1 Flash", "arena-deepseek"),
                               ("Grok 4.7 (xhigh)", "arena-xai"), ("Kimi K2", "arena-moonshot"),
                               ("GLM-5.3 (max)", "analysis-zai"), ("Muse Spark 1.3", "arena-meta"), ("Qwen4 Max", "arena-alibaba"),
                               ("MiMo-V2.6-Pro", "analysis-xiaomi"), ("Xiaomi model", "analysis-xiaomi")] {
            let point = AnalysisChart.Point(label: label, value: 1, detailsURL: nil, color: "")
            XCTAssertEqual(point.logoAsset, asset)
            XCTAssertNotNil(UIImage(named: asset))
        }
        XCTAssertNil(AnalysisChart.Point(label: "Unknown model", value: 1, detailsURL: nil, color: "").logoAsset)
        XCTAssertNil(AnalysisChart.Point(label: "NotGPT", value: 1, detailsURL: nil, color: "").logoAsset)
        for asset in ["arena-openai", "arena-anthropic", "arena-xai"] {
            XCTAssertEqual(UIImage(named: asset)?.renderingMode, .alwaysTemplate,
                           "Monochrome provider logos must adapt to the chart's semantic dark-mode tint")
        }
        for asset in ["analysis-zai", "analysis-xiaomi", "arena-alibaba"] {
            XCTAssertEqual(UIImage(named: asset)?.renderingMode, .alwaysOriginal,
                           "Multicolor provider logos must preserve their original artwork")
        }
    }
    func testAnalysisChartLabelsAndZeroBasedScale() {
        for (label, name, variant) in [("GPT-6 Astra (max)", "GPT-6 Astra", "(max)"),
                                      ("Model (preview) (high)", "Model (preview)", "(high)"),
                                      ("MiMo-V2.6-Pro", "MiMo-V2.6-Pro", ""),
                                      ("Model (unfinished", "Model (unfinished", "")] {
            let point = AnalysisChart.Point(label: label, value: 0, detailsURL: nil, color: "")
            XCTAssertEqual(point.name, name); XCTAssertEqual(point.variant, variant)
        }
        let values = [0.0, 0.133, Double.greatestFiniteMagnitude]
        for maximum in values {
            let chart = AnalysisChart(id: "cost", points: [
                .init(label: "A", value: maximum, detailsURL: nil, color: ""),
                .init(label: "B", value: maximum / 2, detailsURL: nil, color: "")
            ])
            XCTAssertGreaterThan(chart.maximum, 0)
            XCTAssertTrue(chart.maximum.isFinite)
            XCTAssertEqual(chart.points[1].value / chart.maximum, maximum == 0 ? 0 : 0.5)
            XCTAssertEqual(chart.points[0].value / chart.maximum, maximum == 0 ? 0 : 1)
        }
        XCTAssertEqual(AnalysisChart(id: "cost", points: []).maximum, 1)
    }
    func testNativeReleaseVersionAndNewLogos() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "1.4")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, "26")
        for code in ["featured", "github", "artificialAnalysis"] {
            XCTAssertNotNil(UIImage(named: Channel(.object(["channelCode": .string(code)])).assetName))
        }
    }
    @MainActor func testOverviewIconReusesOriginalAppLogo() throws {
        let overview = Channel(.object(["channelCode": .string("featured")]))
        XCTAssertEqual(overview.assetName, "InfoHubLogo")
        let icon = try XCTUnwrap(UIImage(named: overview.assetName))
        XCTAssertNotEqual(icon.renderingMode, .alwaysTemplate, "Keep the original app logo colors in every selection state")
        let menuIcon = try XCTUnwrap(ChannelIcon.menuImage(for: overview))
        XCTAssertNotEqual(menuIcon.renderingMode, .alwaysTemplate)
        XCTAssertEqual(menuIcon.size, CGSize(width: 20, height: 20))
        XCTAssertEqual(Channel(.object(["id": .string("featured"), "isRss": .bool(true)])).assetName, "channel-featured")
        XCTAssertEqual(Channel(.object(["channelCode": .string("sina")])).assetName, "channel-sina")
    }
    func testServerChannelIsCompatibleWithExistingClients() {
        let channel = Channel(.object(["id": .number(1), "channelCode": .string("sina"), "name": .string("新浪微博"), "description": .string("热榜"), "isDefaultSubscribed": .bool(true)]))
        XCTAssertEqual(channel.raw["title"].text, "新浪微博")
        XCTAssertEqual(channel.raw["desc"].text, "热榜")
        XCTAssertTrue(channel.raw["enable"].flag)
        XCTAssertEqual(channel.id, "sina")
    }
    func testChannelSyncPreservesUnknownFieldsAndNumericID() throws {
        let original = Data(#"{"id":12,"channelCode":"future-channel","title":"Future","enable":true,"futureSetting":{"mode":2}}"#.utf8)
        let raw = try JSONDecoder().decode(JSON.self, from: original)
        var channel = Channel(raw)
        channel.enabled = false
        let restored = try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(channel.raw))
        XCTAssertEqual(restored["id"], .number(12))
        XCTAssertEqual(restored["futureSetting"], raw["futureSetting"])
        XCTAssertFalse(channel.supported)
        XCTAssertFalse(restored["enable"].flag)
    }
    func testProviderVariantsAndUnsafeLinks() throws {
        let raw = try JSONDecoder().decode(JSON.self, from: Data(#"{"name":"电影","rate":"7.2","coverUrl":"https://example.com/cover.jpg","link":"javascript:alert(1)"}"#.utf8))
        let movie = NewsItem(raw: raw, index: 0)
        XCTAssertEqual(movie.title, "电影")
        XCTAssertNotNil(movie.image)
        XCTAssertNil(movie.url)
        XCTAssertNil(webURL("file:///etc/passwd"))
        XCTAssertNil(webURL("https:///"))
    }
    func testTreemapPreservesAreaAndBounds() {
        let items = [10.0, 20, 30, 40].enumerated().map { NewsItem(raw: .object(["value": .array([.number($0.element)])]), index: $0.offset) }
        for size in [CGSize(width: 360, height: 600), CGSize(width: 360, height: 240), CGSize(width: 800, height: 280)] {
            let bounds = CGRect(origin: .zero, size: size)
            let rects = stockRects(items, in: bounds)
            XCTAssertEqual(rects.count, items.count)
            XCTAssertEqual(rects.reduce(0) { $0 + $1.width * $1.height }, bounds.width * bounds.height, accuracy: 0.1)
            for rect in rects { XCTAssertTrue(bounds.contains(rect)) }
        }
    }
    func testStockPaletteContrastAndDirectionInBothAppearances() {
        func components(_ color: Color, _ traits: UITraitCollection) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a))
            return (r, g, b, a)
        }
        func luminance(_ rgba: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Double {
            func linear(_ value: CGFloat) -> Double { value <= 0.04045 ? Double(value / 12.92) : pow(Double((value + 0.055) / 1.055), 2.4) }
            return 0.2126 * linear(rgba.0) + 0.7152 * linear(rgba.1) + 0.0722 * linear(rgba.2)
        }
        for scheme in [ColorScheme.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
            for change in [-4.0, -3, -1, -0.1, 0, 0.1, 1, 3, 4] {
                let background = components(stockBackground(change, colorScheme: scheme), traits)
                XCTAssertEqual(background.3, 1, "Use opaque, scheme-specific fills rather than faded light colors")
                if change < 0 { XCTAssertGreaterThan(background.1, background.0) }
                if change > 0 { XCTAssertGreaterThan(background.0, background.1) }
                for text in [Color.primary, stockChangeColor(change, colorScheme: scheme)] {
                    let values = [luminance(background), luminance(components(text, traits))].sorted()
                    XCTAssertGreaterThanOrEqual((values[1] + 0.05) / (values[0] + 0.05), 4.5, "\(scheme), \(change), \(text)")
                }
            }
        }
    }
    @MainActor func testStockMapKeepsFeaturedHeight() throws {
        let items = [-4.0, -0.1, 0, 4].enumerated().map {
            NewsItem(raw: .object(["name": .string("板块 \($0.offset)"), "value": .array([.number(10), .number(1), .number($0.element)])]), index: $0.offset)
        }
        for scheme in [ColorScheme.light, .dark] {
            let renderer = ImageRenderer(content: StockMap(items: items, height: 240).frame(width: 360)
                .environment(AppStore()).environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, .large))
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertEqual(image.size, CGSize(width: 360, height: 240))
            let attachment = XCTAttachment(image: image)
            attachment.name = "Featured-stock-\(scheme)"; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
}

private final class ProfileFixtureProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, String, TimeInterval))?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "profile.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var captured = request
        if captured.httpBody == nil, let stream = captured.httpBodyStream {
            stream.open(); defer { stream.close() }
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            captured.httpBody = data
        }
        guard let url = request.url, let (status, body, delay) = Self.handler?(captured) else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

private final class AuthFixtureProtocol: URLProtocol {
    static var signInToken = "fixture-a"
    static var onDelayed: (() -> Void)?
    static var onRestore: (() -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let status: Int
        let body: String
        let delay: TimeInterval
        switch url.path {
        case "/api/user/sign-in":
            status = 200; body = "{\"accessToken\":\"\(Self.signInToken)\"}"; delay = 0
        case "/api/user/overview-settings":
            status = 200; body = #"{"content":null,"version":null}"#; delay = 0
        case "/api/user/me":
            let isA = request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-a"
            status = 200; body = isA ? #"{"name":"Account A","email":"a@example.invalid"}"# : #"{"name":"Account B","email":"b@example.invalid"}"#; delay = 0
        case "/api/delayed-unauthorized":
            Self.onDelayed?(); status = 401; body = "{}"; delay = 0.4
        case "/api/user/news-channel-config":
            Self.onRestore?(); status = 200
            body = #"{"content":"[{\"id\":\"cloud\",\"title\":\"Cloud\",\"isRss\":true,\"enable\":true}]","version":"1"}"#
            delay = 0.4
        default: status = 401; body = "{}"; delay = 0
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

private final class RSSResourceProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "zchengb.top" && ["/api/rss-resource", "/api/rss-news"].contains(request.url?.path ?? "")
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
        let data = Data((url.path == "/api/rss-news" ? "[]" : #"{"description":"Fixture feed","iconUrl":"https://example.org/feed-icon.png"}"#).utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
