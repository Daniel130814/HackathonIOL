import Foundation

struct MonthlyAllocation: Codable, Identifiable, Equatable {
    let symbol: String
    var percent: Int
    var locked = false
    var id: String { symbol }

    enum CodingKeys: String, CodingKey { case symbol, percent }

    init(symbol: String, percent: Int, locked: Bool = false) {
        self.symbol = symbol
        self.percent = percent
        self.locked = locked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try container.decode(String.self, forKey: .symbol)
        percent = try container.decode(Int.self, forKey: .percent)
    }
}

enum Allocation {
    static func scale(_ values: [Int], to total: Int) -> [Int] {
        guard !values.isEmpty else { return [] }
        let sum = values.reduce(0, +)
        let raw = values.map { sum == 0 ? Double(total) / Double(values.count) : Double($0 * total) / Double(sum) }
        var result = raw.map { Int(floor($0 + 1e-9)) }
        let order = raw.indices.sorted {
            let left = raw[$0] - Double(result[$0])
            let right = raw[$1] - Double(result[$1])
            return abs(left - right) < 1e-9 ? $0 < $1 : left > right
        }
        for index in order.prefix(max(0, total - result.reduce(0, +))) { result[index] += 1 }
        return result
    }

    static func setting(_ rows: [MonthlyAllocation], at index: Int, to value: Int) -> [MonthlyAllocation] {
        guard rows.indices.contains(index) else { return rows }
        var result = rows
        let fixed = rows.indices.filter { $0 != index && rows[$0].locked }.reduce(0) { $0 + rows[$1].percent }
        let free = rows.indices.filter { $0 != index && !rows[$0].locked }
        let maximum = 100 - fixed
        let percentage = free.isEmpty ? maximum : min(maximum, max(0, value))
        result[index].percent = percentage
        let amounts = scale(free.map { rows[$0].percent }, to: maximum - percentage)
        for (index, amount) in zip(free, amounts) { result[index].percent = amount }
        return result
    }

    static func adding(_ symbol: String, to rows: [MonthlyAllocation]) -> [MonthlyAllocation] {
        guard rows.count < 20, !rows.contains(where: { $0.symbol == symbol }) else { return rows }
        let result = rows + [MonthlyAllocation(symbol: symbol, percent: 0)]
        let free = result.filter { !$0.locked }.count
        let pool = 100 - result.filter(\.locked).reduce(0) { $0 + $1.percent }
        return setting(result, at: rows.count, to: Int(floor(Double(pool) / Double(free) + 0.5)))
    }

    static func removing(_ symbol: String, from rows: [MonthlyAllocation]) -> [MonthlyAllocation] {
        var result = rows.filter { $0.symbol != symbol }
        var free = result.indices.filter { !result[$0].locked }
        if free.isEmpty { free = Array(result.indices) }
        let fixed = result.indices.filter { !free.contains($0) }.reduce(0) { $0 + result[$1].percent }
        for (index, amount) in zip(free, scale(free.map { result[$0].percent }, to: 100 - fixed)) {
            result[index].percent = amount
        }
        return result
    }

    static func equalizing(_ rows: [MonthlyAllocation]) -> [MonthlyAllocation] {
        var result = rows
        let free = rows.indices.filter { !rows[$0].locked }
        let pool = 100 - rows.filter(\.locked).reduce(0) { $0 + $1.percent }
        for (index, amount) in zip(free, scale(Array(repeating: 0, count: free.count), to: pool)) {
            result[index].percent = amount
        }
        return result
    }
}
