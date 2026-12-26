import Foundation
import Observation
import Security

enum APIError: LocalizedError {
    case message(String)
    case overviewConflict
    var errorDescription: String? {
        switch self {
        case .message(let message): return message
        case .overviewConflict: return "云端总览已更新"
        }
    }
}

@MainActor @Observable final class Credential {
    static let shared = Credential()
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "cn.zchengb.infohub.native", kSecAttrAccount as String: "accessToken"]
    private(set) var isLoggedIn = false
    private init() { isLoggedIn = token != nil }
    var token: String? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_TEST_FAKE_CREDENTIALS"] == "1" {
            guard let token = UserDefaults.standard.string(forKey: "fixture.authToken"), token.hasPrefix("fixture-") else { return nil }
            return token
        }
        #endif
        var q = Self.query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    func save(_ token: String) throws {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_TEST_FAKE_CREDENTIALS"] == "1" {
            guard token.hasPrefix("fixture-") else { throw APIError.message("测试凭证无效") }
            UserDefaults.standard.set(token, forKey: "fixture.authToken")
            isLoggedIn = true
            return
        }
        #endif
        let data = Data(token.utf8)
        let status = SecItemUpdate(Self.query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = Self.query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw APIError.message("无法安全保存登录凭证") }
        } else if status != errSecSuccess { throw APIError.message("无法更新登录凭证") }
        isLoggedIn = true
    }
    func clear() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_TEST_FAKE_CREDENTIALS"] == "1" {
            UserDefaults.standard.removeObject(forKey: "fixture.authToken")
            isLoggedIn = false
            return
        }
        #endif
        SecItemDelete(Self.query as CFDictionary)
        isLoggedIn = token != nil
    }
    func clear(ifMatching expected: String) {
        guard token == expected else { return }
        clear()
    }
}

struct API {
    let baseURL: URL
    let session: URLSession
    init(baseURL: URL? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL ?? URL(string: Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String ?? "https://zchengb.top/api")!
        self.session = session
    }
    func request(_ path: String, body: JSON? = nil, query: [URLQueryItem] = [], requiredToken: String? = nil,
                 method: String? = nil) async throws -> JSON {
        #if DEBUG
        // Explicit subscription UI fixtures intercept every request, including writes and cloud sync.
        if let scenario = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS"],
           ["success", "subscribe-error", "load-error", "empty", "feed", "channel-error"].contains(scenario) {
            if path == "normal-news", scenario == "channel-error",
               !query.contains(URLQueryItem(name: "omitFailedChannels", value: "true")) {
                throw APIError.message("未启用频道错误识别")
            }
            if path == "user/news-channel-config", ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_LOGIN_STATE"] == "1" {
                return body == nil ? .object(["content": .string("")]) : .object(["newVersion": .string("fixture-upload")])
            }
            return try await RSSUITestAPI.shared.request(path, scenario: scenario)
        }
        #endif
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!, timeoutInterval: 30)
        request.httpMethod = method ?? (body == nil ? "GET" : "POST")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try JSONEncoder().encode(body) }
        return try await send(request, path: path, requiredToken: requiredToken)
    }

    // The public proxy lives beside /api and must never receive the user's InfoHub token.
    func polymarketPage(category: Polymarket.Category, cursor: String?) async throws -> Polymarket {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] == "1" {
            let payload = try await RSSUITestAPI.shared.request("polymarket/api/events", scenario: "success")
            return try Polymarket(payload: payload, category: category)
        }
        #endif
        var url = baseURL.deletingLastPathComponent().appendingPathComponent("polymarket/api/events")
        if category != .all || cursor != nil { url.appendPathComponent(category.rawValue) }
        if let cursor {
            guard Polymarket.validCursor(cursor) else { throw APIError.message("预测事件分页无效") }
            url.appendPathComponent(cursor)
        }
        let payload = try await publicJSON(at: url, error: "预测事件暂时不可用")
        return try Polymarket(payload: payload, category: category)
    }

    func metalPrices(for period: MetalPeriod) async throws -> [MetalPeriod: PreciousMetals] {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_METALS"] == "1" ||
            ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] == "1" {
            let payload = try await RSSUITestAPI.shared.request(period.path, scenario: "success")
            return try PreciousMetals.snapshots(payload, for: period)
        }
        #endif
        let payload = try await publicJSON(at: baseURL.appendingPathComponent(period.path), error: "金银价格暂时不可用")
        return try PreciousMetals.snapshots(payload, for: period)
    }

    private func publicJSON(at url: URL, error: String) async throws -> JSON {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS"] != nil ||
            (ProcessInfo.processInfo.environment["INFOHUB_TEST_FAKE_CREDENTIALS"] == "1" && baseURL.host?.hasSuffix(".invalid") != true) {
            throw APIError.message("测试请求必须使用隔离服务")
        }
        #endif
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.message(error)
        }
        try Task.checkCancellation()
        return try JSONDecoder().decode(JSON.self, from: data)
    }

    func overviewSettings(token: String) async throws -> (settings: OverviewSettings, version: Int)? {
        let response = try await request("user/overview-settings", requiredToken: token)
        if response.object["content"] == .null, response.object["version"] == .null { return nil }
        guard case .number(let rawVersion) = response["version"], let version = Int(exactly: rawVersion), version >= 0 else {
            throw APIError.message("总览配置版本无效")
        }
        let content = try JSONEncoder().encode(response["content"])
        return (try JSONDecoder().decode(OverviewSettings.self, from: content), version)
    }

    func uploadOverview(_ settings: OverviewSettings, version: Int?, token: String) async throws {
        let content = try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(settings))
        let body = JSON.object(["content": content, "expectedVersion": version.map { .number(Double($0)) } ?? .null])
        let response = try await request("user/overview-settings", body: body, requiredToken: token, method: "PUT")
        guard response["content"] == content, case .number(let rawVersion) = response["version"],
              let confirmedVersion = Int(exactly: rawVersion), confirmedVersion >= 0 else {
            throw APIError.message("云端未确认总览配置")
        }
    }

    func updateUserInfo(name: String, avatar: Data?, requiredToken: String) async throws -> JSON {
        #if DEBUG
        if let scenario = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS"],
           ["success", "subscribe-error", "load-error", "empty", "feed", "channel-error"].contains(scenario) {
            guard await Credential.shared.token == requiredToken else { throw CancellationError() }
            return try await RSSUITestAPI.shared.updateUserInfo(name: name, avatar: avatar, scenario: scenario)
        }
        #endif
        let boundary = "InfoHub-\(UUID().uuidString)"
        var body = Data()
        func append(_ text: String) { body.append(contentsOf: text.utf8) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"name\"\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n\(name)\r\n")
        if let avatar {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"avatar.png\"\r\nContent-Type: image/png\r\n\r\n")
            body.append(avatar)
            append("\r\n")
        }
        append("--\(boundary)--\r\n")
        var request = URLRequest(url: baseURL.appendingPathComponent("user/me"), timeoutInterval: 30)
        request.httpMethod = "PATCH"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await send(request, path: "user/me", requiredToken: requiredToken)
    }
    private func send(_ input: URLRequest, path: String, requiredToken: String?) async throws -> JSON {
        #if DEBUG
        if ProcessInfo.processInfo.environment["INFOHUB_TEST_FAKE_CREDENTIALS"] == "1", baseURL.host?.hasSuffix(".invalid") != true {
            throw APIError.message("测试请求必须使用隔离服务")
        }
        #endif
        var request = input
        let token = await Credential.shared.token
        if let requiredToken, token != requiredToken { throw CancellationError() }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw APIError.message("服务器响应无效") }
        if response.statusCode == 401 {
            if let token, !["user/sign-in", "sign-in-verification-code/email"].contains(path) {
                await Credential.shared.clear(ifMatching: token)
            }
            throw APIError.message("登录已过期，请重新登录")
        }
        if response.statusCode == 409, path == "user/overview-settings" { throw APIError.overviewConflict }
        guard (200..<300).contains(response.statusCode) else {
            let message = (try? JSONDecoder().decode(JSON.self, from: data))?["message"].text
            throw APIError.message(message?.nilIfEmpty ?? "请求失败（\(response.statusCode)），请稍后重试")
        }
        return data.isEmpty ? .null : try JSONDecoder().decode(JSON.self, from: data)
    }
}

#if DEBUG
private actor RSSUITestAPI {
    static let shared = RSSUITestAPI()
    private var newsAttempts = 0
    private var resourceAttempts = 0
    private var recommendationAttempts = 0
    private var failedMarketOnce = false
    func request(_ path: String, scenario: String) async throws -> JSON {
        let marketResponse = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_MARKET_RESPONSE"]
        if marketResponse == "slow", path == MetalPeriod.month.path || path == "polymarket/api/events" {
            try await Task.sleep(for: .seconds(3))
        }
        if marketResponse == "retry", path == "polymarket/api/events", !failedMarketOnce {
            failedMarketOnce = true
            throw URLError(.notConnectedToInternet)
        }
        let response: String
        switch path {
        case "normal-news" where scenario == "channel-error":
            newsAttempts += 1
            if newsAttempts == 1 { throw URLError(.notConnectedToInternet) }
            response = #"{"sina":[{"title":"重试后加载成功","link":"https://example.org/story"}]}"#
        case "rss-news" where scenario == "channel-error":
            response = #"[{"rssUrl":"https://example.org/fixture.xml","error":true,"items":[]}]"#
        case "rss-recommendations":
            recommendationAttempts += 1
            if scenario == "load-error", recommendationAttempts == 1 { throw APIError.message("测试推荐加载失败") }
            response = scenario == "empty" ? "[]" : #"[{"id":"fixture-one","title":"测试来源一","rssUrl":"https://example.org/one.xml","description":"独立推荐列表，点击即可订阅","iconUrl":""},{"id":"fixture-two","title":"测试来源二","rssUrl":"https://example.org/two.xml","description":"无需填写 RSS 创建表单","iconUrl":""}]"#
        case "rss-resource":
            resourceAttempts += 1
            let shouldFail = scenario == "subscribe-error" && resourceAttempts == 1
            try await Task.sleep(for: .milliseconds(500))
            if shouldFail { throw APIError.message("测试订阅失败，请重试") }
            response = #"{"description":"Fixture RSS metadata","iconUrl":""}"#
        case "rss-resource/title": response = #""自定义测试来源""#
        case "news-channels/default" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] == "1":
            response = #"""
            [{"channelCode":"preciousMetals","tabTitle":"金银走势","isExtensionEnabled":true,"isDefaultSubscribed":true},
             {"channelCode":"polymarket","tabTitle":"Polymarket","isExtensionEnabled":true,"isDefaultSubscribed":true}]
            """#
        case "polymarket/api/events":
            response = #"""
            {"fetchedAt":"2026-12-14T07:30:00Z","events":[
              {"slug":"first","title":"测试事件一","volume24hUsd":0,"outcomes":[{"label":"Yes","probability":0.0005},{"label":"No","probability":0.9995}]},
              {"slug":"second","title":"测试事件二","outcomes":[{"label":"第二个选项","probability":0.76}]},
              {"slug":"third","title":"测试事件三","outcomes":[{"label":"Yes","probability":0.52}]},
              {"slug":"fourth","title":"测试事件四","outcomes":[{"label":"No","probability":0.51}]}
            ]}
            """#
        case "news/precious-metals/intraday" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_MARKET_OVERVIEW"] == "1":
            response = #"""
            {"date":"2026-12-14","timeZone":"Asia/Shanghai","series":{
              "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-12T00:00":3000,"2026-12-12T00:01":3100}},
              "silverUsdOz":{"symbol":"XAG","prices":{"2026-12-12T00:00":35,"2026-12-12T00:01":40}},
              "goldCnyGram":{"symbol":"Au(T+D)","sourceUrl":"https://www.sge.com.cn/","prices":{"2026-12-12T00:00":800,"2026-12-12T02:29":808}},
              "silverCnyGram":{"symbol":"Ag(T+D)","sourceUrl":"https://www.sge.com.cn/","prices":{"2026-12-12T00:00":10,"2026-12-12T02:29":9.5}}
            }}
            """#
        case "news-channels/default" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_METALS"] == "1":
            response = #"[{"channelCode":"preciousMetals","tabTitle":"金银走势","isExtensionEnabled":true,"isDefaultSubscribed":true}]"#
        case "news/precious-metals", "news/precious-metals/history":
            response = #"""
            {
              "goldUsdOz":{"fetchedAt":"2026-12-14T07:29:01Z","prices":{"2025-12-13":2300,"2026-07-01":3000,"2026-12-01":3100,"2026-12-11":3200}},
              "silverUsdOz":{"prices":{"2026-12-01":31,"2026-12-11":40}},
              "goldCnyGram":{"prices":{"2026-12-01":700,"2026-12-10":800}},
              "silverCnyGram":{"fetchedAt":"2026-12-14T07:31:02Z","prices":{"2026-12-01":8,"2026-12-10":10}}
            }
            """#
        case "news/precious-metals/intraday":
            response = #"""
            {"date":"2026-12-14","timeZone":"Asia/Shanghai","series":{
              "goldUsdOz":{"symbol":"XAU","prices":{"2026-12-12T00:00":3000,"2026-12-12T00:01":3100}},
              "silverUsdOz":{"symbol":"XAG","prices":{"2026-12-12T00:00":35,"2026-12-12T00:01":40}}
            }}
            """#
        case "news-channels/default" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_APPLE_PODCASTS"] == "1":
            response = #"[{"channelCode":"applePodcasts","title":"Apple Podcasts","isAppEnabled":false,"isExtensionEnabled":true,"isDefaultSubscribed":true}]"#
        case ApplePodcasts.path where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_APPLE_PODCASTS"] == "1":
            response = #"{"episodes":[{"rank":1,"id":"101","title":"测试播客单集","showTitle":"测试节目","url":"https://podcasts.apple.com/cn/podcast/id100?i=101","mediaUrl":"https://audio.example.com/episode.mp3","durationSeconds":2400,"releaseDate":"2026-11-20T12:00:00Z"},{"rank":2,"id":"102","title":"测试外部单集","showTitle":"测试节目","url":"https://podcasts.apple.com/cn/podcast/id100?i=102","mediaUrl":null,"durationSeconds":null}]}"#
        case "news-channels/default":
            response = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_PLAYER"] == "1"
                ? #"[{"channelCode":"xiaoyuzhou","title":"小宇宙","isAppEnabled":true,"enable":true}]"#
                : #"[{"channelCode":"sina","title":"微博","isAppEnabled":true,"enable":true}]"#
        case "rss-news" where scenario == "feed":
            response = #"""
            [
              {"rssUrl":"https://example.org/a.xml","originLink":"https://example.org/","items":[
                {"title":"第一篇测试新闻，较长的标题也应该完整展示","link":"https://example.invalid/article-1","description":"<p>这是一段用于卡片视图的测试摘要。</p>","publishDate":"2026-10-29T10:00:00Z"},
                {"title":"第二篇测试新闻","link":"https://example.invalid/article-2","publishDate":"2026-10-29T09:00:00Z"}
              ]},
              {"rssUrl":"https://example.org/b.xml","originLink":"https://example.invalid/","items":[
                {"title":"另一个频道的测试新闻","link":"https://example.invalid/article-3","thumbnail":"cover-1.jpg","publishDate":"2026-10-29T08:00:00Z"},
                {"title":"第二篇图文报道，较长标题在缩略图旁最多占用两行","link":"https://example.invalid/article-4","thumbnail":"cover-2.jpg","publishDate":"2026-10-28T08:00:00Z"},
                {"title":"没有发布日期的报道","link":"https://example.invalid/article-5","thumbnail":"cover-3.jpg"}
              ]}
            ]
            """#
        case "rss-news": response = "[]"
        case "user/sign-in" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_LOGIN_STATE"] == "1":
            response = #"{"accessToken":"fixture-token"}"#
        case "user/me" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_LOGIN_STATE"] == "1":
            if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_PROFILE_LOAD_ERROR"] == "1" {
                throw APIError.message("测试资料加载失败")
            }
            return fixtureUserInfo()
        case "normal-news" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_PLAYER"] == "1":
            response = #"""
            {"xiaoyuzhou":[
              {"title":"测试播客","author":"测试频道","mediaUrl":"https://audio.invalid/episode.mp3","duration":3600},
              {"title":"第二期节目，较长的标题会自然换行","author":"测试频道","mediaUrl":"https://audio.invalid/episode-2.mp3","duration":1800}
            ]}
            """#
        case "normal-news" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_WEIBO"] == "1":
            response = #"{"sina":[{"title":"这是一条很长的微博热搜标题，用于确认列表只显示一行，并且热度数字完整保留在右侧","link":"https://example.org/weibo-1","properties":{"viewers":2014000}},{"title":"短标题","link":"https://example.org/weibo-2","properties":{"viewers":959000}}]}"#
        case "news/artificial-analysis" where ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_ANALYSIS"] == "1":
            let labels = ["Claude Opus 5.5 (max with fallback)", "GPT-6 Astra (max)", "Gemini 4 Carbon (high)",
                          "GPT-6.1 Sol (max)", "Kimi K3.1 Pro (max)", "Claude Fable 5.1 (max with fallback)",
                          "Extra Model (preview)", "GLM-5.3 (max)", "MiMo-V2.6-Pro"]
            let colors = ["#d97659", "#000000", "#08a953", "#000000", "#1685ed", "#d97659", "#7f4bf3", "#1685ed", "#ff6900"]
            let charts = ["intelligence", "speed", "cost"].map { key in
                let points = labels.enumerated().map { index, label in
                    let value = key == "cost" ? Double(index + 1) * 0.125 : Double(70 - index * 8)
                    return JSON.object(["label": .string(label), "value": .number(value), "color": .string(colors[index]),
                                        "details_url": .string("https://example.invalid/model-\(index)")])
                }
                return JSON.object(["key": .string(key), "points": .array(points)])
            }
            return .object(["charts": .array(charts)])
        case "normal-news", "news/github", "news/artificial-analysis", "app/versions": response = "{}"
        default: throw APIError.message("订阅测试未配置此请求")
        }
        let run = ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS_RUN"] ?? "default"
        let isolated = response.replacingOccurrences(of: "https://example.org/", with: "https://example.org/\(run)/")
            .replacingOccurrences(of: "fixture-feed-", with: "fixture-\(run)-feed-")
        return try JSONDecoder().decode(JSON.self, from: Data(isolated.utf8))
    }
    func updateUserInfo(name: String, avatar: Data?, scenario: String) throws -> JSON {
        guard scenario == "success", ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_LOGIN_STATE"] == "1" else {
            throw APIError.message("资料测试未配置此请求")
        }
        if ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_PROFILE_ERROR"] == "1" {
            throw APIError.message("测试资料保存失败")
        }
        UserDefaults.standard.set(name, forKey: "\(profileKey).name")
        if avatar != nil { UserDefaults.standard.set("https://avatar.invalid/profile.png", forKey: "\(profileKey).avatar") }
        return fixtureUserInfo()
    }
    private var profileKey: String {
        "fixture.profile.\(ProcessInfo.processInfo.environment["INFOHUB_UI_TEST_RSS_RUN"] ?? "default")"
    }
    private func fixtureUserInfo() -> JSON {
        .object(["name": .string(UserDefaults.standard.string(forKey: "\(profileKey).name") ?? "预览用户"),
                 "email": .string("preview@example.invalid"),
                 "avatar": .string(UserDefaults.standard.string(forKey: "\(profileKey).avatar") ?? "")])
    }
}
#endif
