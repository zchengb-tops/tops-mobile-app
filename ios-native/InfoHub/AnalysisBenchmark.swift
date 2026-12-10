import Foundation

enum AnalysisMetric: String, CaseIterable {
    case intelligence, speed, cost

    var title: String {
        switch self {
        case .intelligence: "智能指数"
        case .speed: "输出速度"
        case .cost: "任务成本"
        }
    }
    var unit: String {
        switch self {
        case .intelligence: "指数"
        case .speed: "tokens/s"
        case .cost: "USD/次"
        }
    }
}

struct AnalysisModel: Identifiable {
    struct Reading {
        let value: Double
        let formatted: String
        let fraction: Double
        let rank: Int
    }

    let point: AnalysisChart.Point
    let index: Int
    var readings: [AnalysisMetric: Reading] = [:]
    var detailsURL: URL?
    var id: String { point.label }

    func fits(budget: Double?) -> Bool {
        guard let budget else { return true }
        guard let cost = readings[.cost] else { return false }
        return cost.value <= budget
    }
}

// Join once per response. The three rankings differ in both order and coverage.
struct AnalysisBenchmark {
    let intelligence: AnalysisChart?
    let models: [AnalysisModel]
    let budgets: [Double]
    let plot: AnalysisPlot?

    init(charts: [AnalysisChart]) {
        intelligence = charts.first { $0.id == AnalysisMetric.intelligence.rawValue }
        var rows: [AnalysisModel] = []
        var indices: [String: Int] = [:]
        for metric in AnalysisMetric.allCases {
            guard let chart = charts.first(where: { $0.id == metric.rawValue }) else { continue }
            let maximum = chart.maximum
            let points = chart.points.sorted {
                metric == .cost ? $0.value < $1.value : $0.value > $1.value
            }
            var rank = 0
            for (offset, point) in points.enumerated() {
                if offset == 0 || point.value != points[offset - 1].value { rank = offset + 1 }
                // The variant is part of the label. Two variants can share a details URL.
                let index = indices[point.label] ?? rows.count
                if index == rows.count {
                    indices[point.label] = index
                    rows.append(AnalysisModel(point: point, index: index))
                }
                if rows[index].detailsURL == nil { rows[index].detailsURL = point.detailsURL }
                rows[index].readings[metric] = .init(value: point.value, formatted: chart.formatted(point.value),
                                                     fraction: point.value / maximum, rank: rank)
            }
        }
        models = rows
        let prices = rows.compactMap { $0.readings[.cost]?.value }.sorted()
        budgets = Self.budgetOptions(prices)
        plot = AnalysisPlot(models: rows)
    }

    // Only offer limits that change which models are shown. Include unpriced rows only at "unlimited".
    private static func budgetOptions(_ prices: [Double]) -> [Double] {
        guard let highest = prices.last else { return [] }
        var options: [Double] = []
        var count = 0
        for limit in [0.25, 0.40, 0.60, 1, 2, 5, 10, 20, 50, 100, 200, 500] where limit < highest {
            let included = prices.prefix { $0 <= limit }.count
            if included > count {
                options.append(limit)
                count = included
            }
        }
        return options
    }
}

struct AnalysisPlot {
    struct Mark: Identifiable {
        let model: AnalysisModel
        let x: Double
        let y: Double
        var id: String { model.id }
    }

    let marks: [Mark]
    let costTicks: [Double]
    let scoreTicks: [Double]

    init?(models: [AnalysisModel]) {
        let pairs = models.compactMap { model -> (model: AnalysisModel, cost: Double, score: Double)? in
            guard let cost = model.readings[.cost], let score = model.readings[.intelligence] else { return nil }
            return (model, cost.value, score.value)
        }
        guard let maxCost = pairs.map(\.cost).max(), let maxScore = pairs.map(\.score).max(),
              let minScore = pairs.map(\.score).min() else { return nil }

        // Keep both axes fixed when filtering, with rounded ticks for cents and multi-dollar costs.
        let costCeiling = Self.ceiling(maxCost, divisions: 5)
        let scoreFloor = floor(minScore / 10) * 10
        let scoreRange = Self.ceiling(max(10, maxScore - scoreFloor), divisions: 4)
        costTicks = (0...5).map { Double($0) / 5 * costCeiling }
        scoreTicks = (0...4).map { scoreFloor + Double($0) / 4 * scoreRange }
        marks = pairs.map {
            Mark(model: $0.model, x: $0.cost / costCeiling, y: 1 - ($0.score - scoreFloor) / scoreRange)
        }
    }

    private static func ceiling(_ maximum: Double, divisions: Double) -> Double {
        let interval = max(maximum, 0.01) / divisions
        let magnitude = pow(10, floor(log10(interval)))
        let step = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10].first { $0 * magnitude >= interval } ?? 10
        let result = step * magnitude * divisions
        return result.isFinite ? max(result, maximum) : maximum
    }
}
