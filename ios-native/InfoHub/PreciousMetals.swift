import Foundation
import Observation

enum MetalPeriod: String, CaseIterable {
    case day = "1D", month = "1M", halfYear = "6M", year = "1Y", all = "ALL"

    var path: String {
        switch self {
        case .day: "news/precious-metals/intraday"
        case .all: "news/precious-metals/history"
        default: "news/precious-metals"
        }
    }

    var days: Int? {
        switch self {
        case .day: 1
        case .month: 30
        case .halfYear: 180
        case .year: 365
        case .all: nil
        }
    }
}

struct PreciousMetals {
    static let code = "preciousMetals"

    enum City: String, CaseIterable {
        case london, shanghai
        var name: String { self == .london ? "伦敦" : "上海" }
        var currency: String { self == .london ? "$" : "¥" }
        var unit: String { self == .london ? "美元 / 盎司" : "人民币 / 克" }
    }

    enum Metal: String, CaseIterable {
        case gold, silver
        var name: String { self == .gold ? "黄金" : "白银" }
        func format(_ price: Double) -> String {
            price.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(self == .gold ? 2 : 3)))
        }
    }

    struct Tick: Hashable {
        let stamp: String
        let seconds: TimeInterval
        var day: String { String(stamp.prefix(10)) }
        var display: String {
            stamp.count == 10 ? stamp : stamp.dropFirst(5).replacingOccurrences(of: "-", with: "/").replacingOccurrences(of: "T", with: " ")
        }
        func label(for period: MetalPeriod) -> String {
            switch period {
            case .all: String(stamp.prefix(4))
            case .day: String(stamp.suffix(5))
            case .year: String(stamp.prefix(7))
            default: stamp.dropFirst(5).replacingOccurrences(of: "-", with: "/")
            }
        }
    }

    struct Quote {
        let tick: Tick
        let price: Double
    }

    private struct History {
        let fetchedAt: Date?
        let metal: Metal
        let source: URL?
        let quotes: [Quote]
    }

    struct Series {
        let metal: Metal
        let source: URL?
        let quotes: [Quote]
        let prices: [Tick: Double]
        let stats: [String]

        init(metal: Metal, source: URL?, quotes: [Quote]) {
            self.metal = metal
            self.source = source
            self.quotes = quotes
            prices = Dictionary(uniqueKeysWithValues: quotes.map { ($0.tick, $0.price) })
            let values = quotes.map(\.price)
            if let high = values.max(), let low = values.min() {
                stats = [high, low, values.reduce(0, +) / Double(values.count)].map(metal.format)
            } else {
                stats = []
            }
        }

        func change(_ price: Double) -> Double {
            guard let first = quotes.first else { return 0 }
            return (price / first.price - 1) * 100
        }
    }

    struct LatestQuote: Identifiable {
        let city: City
        let metal: Metal
        let quote: Quote
        let change: Double
        let source: URL?

        var id: String { city.rawValue + "-" + metal.rawValue }
        var title: String { city.name + metal.name + (city == .shanghai ? " T+D" : "") }
    }

    // Gold and silver may have different last trade times, even at the same exchange.
    var latestQuotes: [LatestQuote] {
        markets.flatMap { market in
            market.series.compactMap { series in
                guard let last = series.quotes.last else { return nil }
                return LatestQuote(city: market.city, metal: series.metal, quote: last,
                                   change: series.change(last.price), source: series.source)
            }
        }
    }

    struct Market {
        let city: City
        let latest: Tick?
        let series: [Series]
        let axis: Axis

        func ratio(at tick: Tick) -> Double? {
            guard let gold = series[0].prices[tick], let silver = series[1].prices[tick] else { return nil }
            let ratio = gold / silver
            return ratio.isFinite ? ratio : nil
        }
    }

    struct Axis {
        let lower: Double
        let upper: Double
        let ticks: [Double]

        init(_ series: [Series]) {
            var low = 0.0, high = 0.0
            for line in series {
                for quote in line.quotes {
                    let change = line.change(quote.price)
                    low = min(low, change)
                    high = max(high, change)
                }
            }
            let steps: [Double] = [0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 20, 25, 50, 100, 150, 200, 250, 300, 500, 1000]
            let step = steps.first { $0 >= (high - low) / 3 } ?? ceil(high - low)
            let bottom = low == high ? -1 : Int(floor(low / step + 0.24))
            let top = low == high ? 1 : Int(ceil(high / step - 0.24))
            lower = min(low, Double(bottom) * step)
            upper = max(high, Double(top) * step)
            ticks = (bottom...top).map { Double($0) * step }
        }

        func y(_ change: Double) -> Double { 0.92 - (change - lower) * 0.84 / (upper - lower) }
    }

    let id = UUID()
    let markets: [Market]
    let timeline: [Tick]
    let showsPreviousSession: Bool
    let fetchedAt: Date?

    func x(_ tick: Tick) -> Double {
        guard let start = timeline.first, let end = timeline.last, end != start else { return 0.5 }
        return 0.01 + 0.98 * (tick.seconds - start.seconds) / (end.seconds - start.seconds)
    }

    func nearestTick(to fraction: Double) -> Tick {
        timeline[nearestIndex(to: fraction)]
    }

    func nearestIndex(to fraction: Double) -> Int {
        var left = 0, right = timeline.count - 1
        while left < right {
            let mid = (left + right) / 2
            if fraction < (x(timeline[mid]) + x(timeline[mid + 1])) / 2 { right = mid }
            else { left = mid + 1 }
        }
        return left
    }

    // Treat the supplied timestamps as Beijing wall time even when the phone is abroad.
    private static func formatter(minutes: Bool) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = minutes ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
        return formatter
    }

    static func snapshots(_ payload: JSON, for period: MetalPeriod) throws -> [MetalPeriod: Self] {
        let intraday = period == .day
        let today = payload["date"].text
        let daily = formatter(minutes: false)
        if intraday {
            guard payload["timeZone"].text == "Asia/Shanghai", let date = daily.date(from: today),
                  daily.string(from: date) == today else { throw APIError.message("分时报价日期无效") }
        }
        let data = intraday ? payload["series"] : payload
        let parser = intraday ? formatter(minutes: true) : daily
        var dates = [String: Tick]()
        func history(city: City, metal: Metal) throws -> History {
            try Task.checkCancellation()
            let key = metal.rawValue + (city == .london ? "UsdOz" : "CnyGram")
            let symbol = city == .london ? (metal == .gold ? "XAU" : "XAG") : (metal == .gold ? "Au(T+D)" : "Ag(T+D)")
            let entry = data[key]
            let empty = History(fetchedAt: nil, metal: metal, source: nil, quotes: [])
            guard !intraday || entry["symbol"].text == symbol else { return empty }
            var quotes = [Quote]()
            for (stamp, raw) in entry["prices"].object {
                guard case let .number(price) = raw, price.isFinite, price > 0,
                      stamp.utf8.count == (intraday ? 16 : 10),
                      !intraday || String(stamp.prefix(10)) <= today else { continue }
                if dates[stamp] == nil, let date = parser.date(from: stamp), parser.string(from: date) == stamp {
                    dates[stamp] = Tick(stamp: stamp, seconds: date.timeIntervalSince1970)
                }
                if let tick = dates[stamp] { quotes.append(Quote(tick: tick, price: price)) }
            }
            guard quotes.count >= (intraday ? 1 : 2) else { return empty }
            // Reject a corrupt series before converting its percentage range to axis ticks.
            let values = quotes.map(\.price)
            guard let low = values.min(), let high = values.max(), (high / low * 10000).isFinite,
                  values.reduce(0, +).isFinite else { return empty }
            quotes.sort { $0.tick.seconds < $1.tick.seconds }
            let link = entry["sourceUrl"].text
            let trusted = link.hasPrefix("https://finance.sina.com.cn/") || link.hasPrefix("https://www.sge.com.cn/")
            return History(fetchedAt: newsDate(entry["fetchedAt"].text), metal: metal,
                           source: trusted ? webURL(link) : nil, quotes: quotes)
        }

        var histories = [City: [History]]()
        for city in City.allCases {
            histories[city] = try Metal.allCases.map { try history(city: city, metal: $0) }
        }
        let periods: [MetalPeriod] = intraday || period == .all ? [period] : [.month, .halfYear, .year]
        var results = [MetalPeriod: Self]()
        for range in periods {
            let snapshot = Self(histories: histories, range: range, today: today)
            guard !snapshot.timeline.isEmpty else { throw APIError.message("暂无金银报价") }
            results[range] = snapshot
        }
        return results
    }

    private init(histories: [City: [History]], range: MetalPeriod, today: String) {
        var ticks = Set<Tick>()
        var fetchTimes = [Date]()
        let markets = City.allCases.map { city in
            let lines = histories[city] ?? []
            let latest = lines.compactMap { $0.quotes.last?.tick }.max { $0.seconds < $1.seconds }
            let series = lines.map { line -> Series in
                let quotes: [Quote]
                if let latest, let days = range.days {
                    let start = latest.seconds - Double(days - 1) * 86400
                    quotes = line.quotes.filter { range == .day ? $0.tick.day == latest.day : $0.tick.seconds >= start }
                } else {
                    quotes = line.quotes
                }
                if !quotes.isEmpty, let time = line.fetchedAt { fetchTimes.append(time) }
                ticks.formUnion(quotes.map(\.tick))
                return Series(metal: line.metal, source: line.source, quotes: quotes)
            }
            return Market(city: city, latest: latest, series: series, axis: Axis(series))
        }
        self.markets = markets
        fetchedAt = fetchTimes.max()
        timeline = ticks.sorted { $0.seconds < $1.seconds }
        showsPreviousSession = range == .day && !markets.contains { $0.latest?.day == today }
    }
}

@MainActor @Observable final class MetalsFeed {
    var period = MetalPeriod.month {
        didSet {
            if oldValue != period { requestID += 1; failed = false }
        }
    }
    private var cache = [MetalPeriod: PreciousMetals]()
    private var requestID = 0
    private(set) var failed = false
    var hasLoadedPeriod: Bool { !cache.isEmpty }
    var snapshot: PreciousMetals? { cache[period] }

    func refresh(using api: API) async {
        requestID += 1
        let id = requestID, requested = period
        failed = false
        do {
            let data = try await api.metalPrices(for: requested)
            guard !Task.isCancelled, id == requestID, requested == period else { return }
            cache.merge(data) { _, new in new }
        } catch {
            guard !Task.isCancelled, id == requestID, requested == period else { return }
            failed = true
        }
    }
}
