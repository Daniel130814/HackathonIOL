import Foundation

struct MarketSnapshot: Decodable {
    struct Event: Decodable { let headline, createdAt: String }
    struct Row: Decodable, Identifiable {
        let symbol, kind, updated: String
        let last, previousClose, dayChangePct, sinceEventPct: Double?
        let live: Bool
        var id: String { symbol }
    }
    let updatedAt: String?
    let event: Event?
    let losers, gainers, rows: [Row]
    let notes: [String]
    let scanning: Bool
    let ageS: Double?
}

struct RadarSnapshot: Decodable {
    struct Door: Decodable { let id: String; let rate, vsMepPct: Double? }
    struct Opportunity: Decodable {
        let buyVia, sellVia: String
        let buyRate, sellRate, grossPct, netPct, maxUsd: Double?
        let profitable: Bool
    }
    struct Row: Decodable, Identifiable {
        let id, arsSymbol, usdSymbol, kind, status, reason: String
        let buyUsd, sellUsd, mid, spreadPct, depthBuyUsd, depthSellUsd, ccl, canjePct, vsMepPct: Double?
    }
    let updatedAt: String?
    let mepRef, feePerSidePct: Double?
    let feeSource: String?
    let cheapestBuy, bestSell: Door?
    let opportunities: [Opportunity]
    let rows: [Row]
    let notes: [String]
    let scanning: Bool
    let ageS: Double?
}

enum FXMode: String, CaseIterable, Identifiable, Encodable {
    case rulo, buyUsd = "buy_usd", sellUsd = "sell_usd"
    var id: Self { self }
    var title: String {
        switch self {
        case .rulo: "Rulo"
        case .buyUsd: "Comprar USD"
        case .sellUsd: "Vender USD"
        }
    }
}

struct FXOrderInput: Encodable {
    let mode: FXMode
    let amountArs, amountUsd: Double?

    var isValid: Bool {
        switch mode {
        case .rulo, .buyUsd:
            return amountUsd == nil && amountArs.map { $0.isFinite && $0 > 0 } == true
        case .sellUsd:
            // A missing USD amount means all available dollars; the UI requires an explicit toggle.
            return amountArs == nil && (amountUsd == nil || amountUsd.map { $0.isFinite && $0 > 0 } == true)
        }
    }
}
