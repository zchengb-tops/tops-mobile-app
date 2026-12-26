import Foundation
import Observation

struct Polymarket {
    static let code = "polymarket"
    static let home = "https://zchengb.top/polymarket/"

    enum Category: String, CaseIterable {
        case all, politics, sports, crypto, compute, esports, iran, finance, geopolitics, tech
        case ai, elections, popCulture = "pop-culture", economy, weather, science, business, world, other

        var title: String {
            switch self {
            case .all: "全部"
            case .politics: "政治"
            case .sports: "体育"
            case .crypto: "加密货币"
            case .compute: "算力"
            case .esports: "电竞"
            case .iran: "伊朗"
            case .finance: "金融"
            case .geopolitics: "地缘政治"
            case .tech: "科技"
            case .ai: "人工智能"
            case .elections: "选举"
            case .popCulture: "流行文化"
            case .economy: "经济"
            case .weather: "天气"
            case .science: "科学"
            case .business: "商业"
            case .world: "国际"
            case .other: "其他"
            }
        }
    }

    struct Event: Identifiable {
        let id: String
        let article: NewsItem
        let icon: URL?
        let volume: Double?
        let categories: [Category]
        let outcomes: [Outcome]
        let leader: Int

        init?(_ raw: JSON) {
            guard case .string(let slug) = raw["slug"], slug.wholeMatch(of: #/[a-z0-9][a-z0-9-]{0,254}/#) != nil,
                  case .string(let name) = raw["title"],
                  let title = name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else { return nil }
            let outcomes = raw["outcomes"].array.compactMap(Outcome.init)
            guard let leader = outcomes.indices.max(by: { outcomes[$0].probability < outcomes[$1].probability }) else { return nil }
            let tags = raw["categories"].array.compactMap { Category(rawValue: $0.text) }.filter { $0 != .all }
            self.id = slug
            self.article = NewsItem(raw: .object(["title": .string(title), "link": .string(home + "event/" + slug)]), index: 0)
            self.icon = mediaURL(raw["iconUrl"].text)
            self.volume = volumeUSD(raw)
            self.categories = tags.isEmpty ? [.other] : tags
            self.outcomes = outcomes
            self.leader = leader
        }
    }

    struct Outcome {
        let label: String
        let probability: Double
        let icon: URL?
        let volume: Double?

        init?(_ raw: JSON) {
            guard case .string(let name) = raw["label"],
                  let label = name.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                  case .number(let probability) = raw["probability"], (0...1).contains(probability) else { return nil }
            self.label = label == "Yes" ? "是" : label == "No" ? "否" : label
            self.probability = probability
            self.icon = mediaURL(raw["iconUrl"].text)
            self.volume = volumeUSD(raw)
        }
    }

    let events: [Event]
    let fetchedAt: Date?
    let nextCursor: String?

    init(payload: JSON, category: Category) throws {
        guard case .array(let entries) = payload["events"] else { throw APIError.message("预测事件数据无效") }
        let valid = entries.compactMap(Event.init)
        guard entries.isEmpty || !valid.isEmpty else { throw APIError.message("预测事件数据无效") }
        events = category == .all ? valid : valid.filter { $0.categories.contains(category) }
        fetchedAt = newsDate(payload["fetchedAt"].text)
        switch payload["nextCursor"] {
        case .null: nextCursor = nil
        case .string(let cursor) where Self.validCursor(cursor): nextCursor = cursor
        default: throw APIError.message("预测事件分页无效")
        }
    }

    static func validCursor(_ cursor: String) -> Bool {
        cursor.wholeMatch(of: #/[a-zA-Z0-9_-]{1,2048}={0,2}/#) != nil
    }

    private static func volumeUSD(_ raw: JSON) -> Double? {
        guard case .number(let value) = raw["volume24hUsd"], value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func mediaURL(_ url: String) -> URL? {
        let prefix = home + "media/"
        guard url.hasPrefix(prefix),
              url.dropFirst(prefix.count).wholeMatch(of: #/(?i)(?:[a-z0-9_+-](?:[a-z0-9_.+-]|%20)*/){0,6}[a-z0-9_+-](?:[a-z0-9_.+-]|%20)*\.(?:jpe?g|png|webp|gif|avif)/#) != nil
        else { return nil }
        return webURL(url)
    }
}

@MainActor @Observable final class PolymarketFeed {
    enum Request { case refresh, more }

    private let api: API
    private let defaults: UserDefaults
    private static let categoryKey = "native.polymarket.category"
    private(set) var category: Polymarket.Category
    private(set) var events: [Polymarket.Event] = []
    private(set) var fetchedAt: Date?
    private(set) var nextCursor: String?
    private(set) var loading: Request?
    private(set) var failure: Request?
    private(set) var hasLoadedCategory = false
    private(set) var loaded = false
    private var seenEvents: Set<String> = []
    private var seenCursors: Set<String> = []
    private var emptyPages = 0
    private var requestID = 0

    init(api: API, defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        category = Polymarket.Category(rawValue: defaults.string(forKey: Self.categoryKey) ?? "") ?? .all
    }

    func select(_ selection: Polymarket.Category) {
        guard selection != category else { return }
        requestID += 1
        category = selection
        defaults.set(selection.rawValue, forKey: Self.categoryKey)
        events = []
        fetchedAt = nil
        nextCursor = nil
        loading = nil
        loaded = false
        failure = nil
    }

    // Stop automatic paging if successive pages contain only duplicates or closed events.
    var automaticCursor: String? { loading == .refresh || failure != nil || emptyPages >= 3 ? nil : nextCursor }

    func refresh() async {
        await fetch(cursor: nil)
    }

    func loadMore() async {
        guard let nextCursor, loading == nil else { return }
        await fetch(cursor: nextCursor)
    }

    private func fetch(cursor: String?) async {
        requestID += 1
        let id = requestID
        let request: Request = cursor == nil ? .refresh : .more
        loading = request
        failure = nil
        defer { if id == requestID { loading = nil } }
        do {
            let page = try await api.polymarketPage(category: category, cursor: cursor)
            guard id == requestID, !Task.isCancelled else { return }
            if let cursor {
                if let next = page.nextCursor, next == cursor || seenCursors.contains(next) {
                    throw APIError.message("预测事件分页重复")
                }
                seenCursors.insert(cursor)
            } else {
                events = []
                seenEvents.removeAll()
                seenCursors.removeAll()
                emptyPages = 0
                fetchedAt = page.fetchedAt
            }
            let newEvents = page.events.filter { seenEvents.insert($0.id).inserted }
            events.append(contentsOf: newEvents)
            emptyPages = newEvents.isEmpty ? emptyPages + 1 : 0
            nextCursor = page.nextCursor
            loaded = true
            hasLoadedCategory = true
        } catch {
            guard id == requestID, !Task.isCancelled else { return }
            failure = request
        }
    }
}
