import Foundation
import Observation

// Section names and channel IDs are shared with the extension's overview-settings payload.
enum OverviewSection: String, Codable, CaseIterable, Identifiable {
    case headlines = "热点与市场"
    case reading = "阅读与见闻"
    case technology = "开源与技术"
    case media = "影音生活"
    case subscriptions = "我的订阅"

    var id: String { rawValue }

    static let marketCodes = ["stock", PreciousMetals.code, Polymarket.code]

    var codes: [String] {
        switch self {
        case .headlines: return ["sina", "zhihu"] + Self.marketCodes
        case .reading: return ["sspai", "36kr", "nnGroup", "history"]
        case .technology: return ["github", "tiobe", "arena", CodexRadar.code, "artificialAnalysis"]
        case .media: return ["xiaoyuzhou", ApplePodcasts.code, "bilibili", "doubanMovie"]
        case .subscriptions: return []
        }
    }

    func channels(in catalog: [Channel]) -> [Channel] {
        if self == .subscriptions { return catalog.filter(\.isRSS) }
        return codes.compactMap { code in catalog.first { !$0.isRSS && $0.code == code } }
    }
}

extension Channel {
    var availableInOverview: Bool { supported && (isRSS ? enabled : code != "featured") }

    var overviewDetailID: String {
        let labels = ["sina": "热搜", "zhihu": "热榜", "sspai": "近期文章", "36kr": "热门文章",
                      "nnGroup": "设计阅读", "github": "日榜推荐", "xiaoyuzhou": "播客榜单", "bilibili": "每周必看",
                      "doubanMovie": "电影口碑榜", "tiobe": "语言排行", "arena": "模型排行",
                      PreciousMetals.code: "金银报价", Polymarket.code: "热门预测",
                      CodexRadar.code: "综合 IQ", "artificialAnalysis": "智能指数", "stock": "行情", "history": "历史事件"]
        let detail = isRSS ? "最新文章" : labels[code] ?? "最新资讯"
        return "\(id):\(detail)"
    }
}

struct OverviewSettings: Codable, Equatable {
    var showSectionTitles = false
    var order = OverviewSection.allCases
    var hidden = Set<OverviewSection>()
    var hiddenChannels = Set<String>()
    var hiddenDetails = Set<String>()

    init() {}

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        showSectionTitles = try fields.decode(Bool.self, forKey: .showSectionTitles)
        hiddenChannels = try fields.decode(Set<String>.self, forKey: .hiddenChannels)
        hiddenDetails = try fields.decode(Set<String>.self, forKey: .hiddenDetails)
        // Older extension settings named individual blocks before they were grouped.
        let legacy: [String: (OverviewSection, [String])] = [
            "此刻热议": (.headlines, ["sina", "zhihu"]), "市场动态": (.headlines, OverviewSection.marketCodes),
            "值得一读": (.reading, ["sspai", "36kr", "nnGroup"]), "回望今天": (.reading, ["history"]),
            "更多资讯": (.reading, []), "发现开源": (.technology, ["github"]),
            "技术榜单": (.technology, ["tiobe", "arena", CodexRadar.code, "artificialAnalysis"]),
            "听听看看": (.media, OverviewSection.media.codes)
        ]
        let names = try fields.decode([String].self, forKey: .order)
        var seen = Set<OverviewSection>()
        let requested = names.compactMap { OverviewSection(rawValue: $0) ?? legacy[$0]?.0 }
        order = (requested + OverviewSection.allCases).filter { seen.insert($0).inserted }
        for name in try fields.decode([String].self, forKey: .hidden) {
            if let section = OverviewSection(rawValue: name) { hidden.insert(section) }
            else if let block = legacy[name] { hiddenChannels.formUnion(block.1) }
        }
    }

    func includes(_ channel: Channel) -> Bool {
        !hiddenChannels.contains(channel.id) && (hiddenDetails.isEmpty || !hiddenDetails.contains(channel.overviewDetailID))
    }

    mutating func setVisible(_ visible: Bool, channel: Channel) {
        hiddenDetails.remove(channel.overviewDetailID)
        if visible { hiddenChannels.remove(channel.id) }
        else { hiddenChannels.insert(channel.id) }
    }

    mutating func setVisible(_ visible: Bool, section: OverviewSection) {
        if visible { hidden.remove(section) }
        else { hidden.insert(section) }
    }

    func visibleChannels(in section: OverviewSection, catalog: [Channel]) -> [Channel] {
        guard !hidden.contains(section) else { return [] }
        return section.channels(in: catalog).filter { $0.availableInOverview && includes($0) }
    }

    func marketPreviews(in catalog: [Channel]) -> Set<String> {
        Set(visibleChannels(in: .headlines, catalog: catalog).map(\.code))
            .intersection([PreciousMetals.code, Polymarket.code])
    }

    func hasSelection(in catalog: [Channel]) -> Bool {
        order.contains { !visibleChannels(in: $0, catalog: catalog).isEmpty }
    }
}

@MainActor @Observable final class OverviewPreferences {
    enum Issue {
        case conflict(OverviewSettings, version: Int)
        case failed
    }

    private struct Snapshot: Codable {
        let local: OverviewSettings
        let synced: OverviewSettings?
    }

    private let defaults: UserDefaults
    private(set) var owner: String
    private(set) var issue: Issue?
    private var snapshot: Snapshot?
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    var saved: OverviewSettings? { snapshot?.local }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        owner = defaults.string(forKey: "native.overview.owner") ?? ""
        snapshot = readSnapshot()
    }

    private var key: String { owner.isEmpty ? "native.overview.guest" : "native.overview.user.\(owner)" }

    private func readSnapshot() -> Snapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    private func persist(_ local: OverviewSettings, synced: OverviewSettings?) throws {
        let next = Snapshot(local: local, synced: synced)
        defaults.set(try JSONEncoder().encode(next), forKey: key)
        snapshot = next
        issue = nil
    }

    func save(_ settings: OverviewSettings) throws {
        stopSync()
        try persist(settings, synced: snapshot?.synced)
    }

    func activate(email: String) {
        let account = email.lowercased()
        guard !account.isEmpty, owner != account else { return }
        stopSync()
        // Only the first signed-in account inherits guest edits. Logout retains its local layout.
        let guest = owner.isEmpty ? defaults.data(forKey: key) : nil
        owner = account
        if let guest, defaults.data(forKey: key) == nil { defaults.set(guest, forKey: key) }
        snapshot = readSnapshot()
        defaults.set(account, forKey: "native.overview.owner")
    }

    func stopSync() {
        syncTask?.cancel()
        syncTask = nil
        issue = nil
    }

    func useCloudCopy() throws {
        guard case .conflict(let cloud, _) = issue else { return }
        try persist(cloud, synced: cloud)
    }

    @discardableResult
    func sync(api: API, email: String, enabled: Bool, keepLocalVersion: Int? = nil) -> Task<Void, Never>? {
        stopSync()
        guard enabled, !owner.isEmpty, owner == email.lowercased(), let token = Credential.shared.token else { return nil }
        let task = Task {
            do {
                do {
                    try await reconcile(api: api, token: token, keepLocalVersion: keepLocalVersion)
                } catch APIError.overviewConflict {
                    // A concurrent save invalidates the previous choice. Compare the latest copy once.
                    try await reconcile(api: api, token: token, keepLocalVersion: nil)
                }
            } catch {
                guard !Task.isCancelled, Credential.shared.token == token else { return }
                issue = .failed
            }
        }
        syncTask = task
        return task
    }

    private func reconcile(api: API, token: String, keepLocalVersion: Int?) async throws {
        try Task.checkCancellation()
        let remote = try await api.overviewSettings(token: token)
        guard !Task.isCancelled, Credential.shared.token == token else { return }
        if let remote {
            if saved == nil || saved == snapshot?.synced || saved == remote.settings {
                try persist(remote.settings, synced: remote.settings)
                return
            }
            if remote.settings != snapshot?.synced && keepLocalVersion != remote.version {
                issue = .conflict(remote.settings, version: remote.version)
                return
            }
        }
        guard let saved else { return }
        try await api.uploadOverview(saved, version: remote?.version, token: token)
        guard !Task.isCancelled, Credential.shared.token == token else { return }
        try persist(saved, synced: saved)
    }
}
