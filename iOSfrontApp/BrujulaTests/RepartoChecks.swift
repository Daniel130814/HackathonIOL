import Foundation

@main
struct RepartoChecks {
    static func main() {
        func p(_ rows: [MonthlyAllocation]) -> [Int] { rows.map(\.percent) }
        var rows = Allocation.adding("NVDA", to: [])
        precondition(p(rows) == [100])
        rows = Allocation.adding("AAPL", to: rows)
        precondition(p(rows) == [50, 50])
        rows = Allocation.setting(rows, at: 0, to: 70)
        rows = Allocation.adding("MSFT", to: rows)
        precondition(p(rows) == [47, 20, 33])
        precondition(p(Allocation.removing("MSFT", from: rows)) == [70, 30])
        rows = []
        for symbol in ["YPFD", "SPY", "GGAL", "BYMA", "SAN", "VIST"] {
            rows = Allocation.adding(symbol, to: rows)
        }
        precondition(p(rows) == [17, 17, 17, 16, 16, 17])
        for (index, value) in [10, 20, 15, 10].enumerated() {
            rows = Allocation.setting(rows, at: index, to: value)
            rows[index].locked = true
        }
        rows = Allocation.setting(rows, at: 4, to: 40)
        precondition(p(rows) == [10, 20, 15, 10, 40, 5])
        rows = Allocation.setting(rows, at: 5, to: 10)
        precondition(p(rows) == [10, 20, 15, 10, 35, 10])
        precondition(Allocation.scale([10, 20, 15, 10, 40, 10], to: 100) == [10, 19, 14, 10, 38, 9])
        rows = [MonthlyAllocation(symbol: "A", percent: 40, locked: true),
                MonthlyAllocation(symbol: "B", percent: 50), MonthlyAllocation(symbol: "C", percent: 10)]
        precondition(p(Allocation.equalizing(rows)) == [40, 30, 30])
        rows[1].locked = true
        precondition(Allocation.setting(rows, at: 2, to: 90) == rows)
        precondition(Allocation.adding("A", to: rows) == rows)
        print("Reparto Swift: todos los casos de referencia OK")
    }
}
