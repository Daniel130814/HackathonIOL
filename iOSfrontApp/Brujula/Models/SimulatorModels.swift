import Foundation

struct SimulatorHealth: Decodable {
    let status, mode: String
    let source: String?
    let ordersEnabled: Bool?

    var usesOfficialAPI: Bool { status == "ok" && mode == "sim" && source == "api_iol" }
}

struct SimulatorOverview: Decodable {
    struct Cash: Decodable {
        let t0, t1, usd: Double?
        var totalArs: Double? {
            guard let t0, let t1 else { return nil }
            return t0 + t1
        }
    }
    struct Position: Decodable, Identifiable {
        let symbol: String
        let type: String?
        let quantity, available, price, avgPrice, valueArs, pnlArs: Double?
        let protected: Bool?
        var id: String { symbol }
    }
    struct Protection: Decodable, Identifiable {
        let id, runId, symbol, type: String
        let triggerPrice, quantity: Double
    }
    struct FX: Decodable { let mepRef: Double?; let bestRulo: RadarSnapshot.Opportunity? }

    let mode: String
    let ordersEnabled: Bool
    let equityStartArs, equityNowArs, pnlArs, pnlPct, usdValuedAtMep: Double?
    let cash: Cash
    let positions: [Position]
    let openOrders: [SimulatorOrder]
    let protections: [Protection]
    let runs: [SimulatorRun]
    let fx: FX?
    let lastError: String?
    let updatedAt: String

    var equityUsd: Double? {
        guard let equityNowArs, let usdValuedAtMep, usdValuedAtMep > 0 else { return nil }
        return equityNowArs / usdValuedAtMep
    }
}

struct SimulatorOrder: Decodable {
    let orderId: String?
    let symbol, side, status: String
    let quantity, limitPrice, filledQuantity, avgPrice, amount: Double?
    let amountArs: Double?
    let currency, term, settlementTerm, createdAt, runId: String?
    let stop, take, message, reason, role: String?
    let sinceEventPct, dayChangePct: Double?
}

struct SimulatorRun: Decodable, Identifiable {
    let runId, playTitle, kind, headline: String?
    let status: String
    let createdAt: String?
    let pnlNetArs, pnlNetPct: Double?
    let notes: [String]?
    let orders: [SimulatorOrder]?
    var id: String { runId ?? status }
}

struct ManualOrderInput: Encodable {
    let playId = "manual"
    let symbol: String
    let side: OrderSide
    let amount, quantity, limitPrice: Double?

    var isValid: Bool {
        if let limitPrice, !limitPrice.isFinite || limitPrice <= 0 { return false }
        let sizing = [amount, quantity].compactMap { $0 }
        return !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && sizing.count == 1 && sizing.allSatisfy { $0.isFinite && $0 > 0 }
    }
}

struct OperationProposal: Decodable {
    struct Play: Decodable { let id, title: String }
    struct Check: Decodable { let level, title, detail: String }
    struct FX: Decodable { let netArs, netPct: Double? }

    let proposalId: String
    let expiresInS: Double
    let play: Play
    let orders: [SimulatorOrder]
    let checks: [Check]
    let warning: String
    let budgetArs, breakevenPct: Double?
    let canExecute: Bool
    let fx: FX?

    var allowsExecution: Bool {
        canExecute && ["manual", "rulo", "buy_usd", "sell_usd"].contains(play.id) && !checks.contains { $0.level.lowercased() == "red" }
            && orders.contains { $0.status == "ok" && ($0.quantity ?? 0) > 0 }
    }
}

struct ReviewedOperationProposal: Identifiable {
    let proposal: OperationProposal
    let expiresAt: Date
    var id: String { proposal.proposalId }

    init(_ proposal: OperationProposal, requestStartedAt: Date = Date()) {
        self.proposal = proposal
        // Starting before the request keeps the local deadline conservative.
        expiresAt = requestStartedAt.addingTimeInterval(max(0, proposal.expiresInS))
    }

    var isExpired: Bool { Date() >= expiresAt }
}

struct SimulatorCancellation: Decodable { let orderId, status: String }

func operationStatusText(_ status: String) -> String {
    switch status {
    case "pending": "Pendiente"
    case "partial": "Parcial"
    case "filled": "Ejecutada"
    case "cancelled": "Cancelada"
    case "rejected": "Rechazada"
    case "open": "Abierta"
    case "closed": "Cerrada"
    case "executing": "En ejecución"
    case "blocked": "Bloqueada"
    case "skipped": "Omitida"
    case "ok": "Disponible"
    default: status
    }
}

/// An explanation of the proposed amounts, not a valuation or price forecast.
/// Costs are illustrative: the proposal supplies a rounded round-trip reference,
/// which is split equally between entry and exit for the examples below.
struct RetailOrderAnalysis {
    struct Scenario: Identifiable {
        let changePct: Double
        let grossResult: Double
        let netResult: Double?
        var id: Double { changePct }
    }

    let order: SimulatorOrder
    let grossAmount: Double?
    let referenceRoundTripPct: Double?
    let cashAvailable: Double?
    let portfolioSharePct: Double?

    init(order: SimulatorOrder, referenceRoundTripPct: Double?, overview: SimulatorOverview?) {
        self.order = order
        let supportedCurrency = ["ARS", "USD"].contains(order.currency ?? "")
        let amount = order.amount.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        grossAmount = supportedCurrency ? amount : nil
        self.referenceRoundTripPct = referenceRoundTripPct.flatMap {
            $0.isFinite && $0 >= 0 && $0 < 100 ? $0 : nil
        }
        let cash = order.currency == "ARS" ? overview?.cash.t0 : order.currency == "USD" ? overview?.cash.usd : nil
        cashAvailable = cash.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }

        // USD exposure uses the conversion supplied with this proposal. Never mix currencies.
        let amountArs = order.currency == "ARS" ? amount : order.amountArs
        let held = overview?.positions.filter { $0.symbol == order.symbol } ?? []
        let values = held.compactMap(\.valueArs)
        if supportedCurrency, let overview, let equity = overview.equityNowArs,
           equity.isFinite, equity > 0, let amountArs, amountArs.isFinite, amountArs > 0,
           values.count == held.count, values.allSatisfy({ $0.isFinite && $0 >= 0 }) {
            portfolioSharePct = (values.reduce(0, +) + amountArs) / equity * 100
        } else {
            portfolioSharePct = nil
        }
    }

    private var feeRate: Double? { referenceRoundTripPct.map { $0 / 200 } }
    var entryCost: Double? {
        guard let grossAmount, let feeRate else { return nil }
        return grossAmount * feeRate
    }
    var estimatedDebit: Double? {
        guard let grossAmount, let entryCost else { return nil }
        return grossAmount + entryCost
    }
    var remainingCash: Double? {
        guard let cashAvailable, let estimatedDebit else { return nil }
        return cashAvailable - estimatedDebit
    }
    var cashUsePct: Double? {
        guard let cashAvailable, cashAvailable > 0, let estimatedDebit else { return nil }
        return estimatedDebit / cashAvailable * 100
    }
    var breakEvenRisePct: Double? {
        guard let feeRate else { return nil }
        return ((1 + feeRate) / (1 - feeRate) - 1) * 100
    }
    var scenarios: [Scenario] {
        guard let grossAmount else { return [] }
        return [-3.0, 0, 5.0].map { change in
            let exitAmount = grossAmount * (1 + change / 100)
            let net = feeRate.map { exitAmount * (1 - $0) - grossAmount * (1 + $0) }
            return Scenario(changePct: change, grossResult: exitAmount - grossAmount, netResult: net)
        }
    }
}

/// Translate service and market wording into decisions a customer can act on.
enum InvestorCopy {
    static func message(_ raw: String) -> String {
        let text = raw.lowercased()
        if text.contains("sin puntas de hoy") {
            return "No hay precios de compra y venta actualizados para esta cuenta. Por seguridad, esta operación no está disponible."
        }
        if text.contains("puntas finas") {
            return "La cantidad se redujo porque hay pocas ofertas disponibles al precio solicitado."
        }
        if text.contains("no hay punta") {
            return "No hay una oferta cercana al último precio. Revisá el precio máximo que querés pagar antes de continuar."
        }
        if text.contains("fomo") { return "Suba fuerte en el día" }
        if text.contains("llegaste tarde") {
            return "El precio ya tuvo una suba importante hoy. Eso no asegura que vaya a seguir subiendo; revisá si el precio todavía encaja con tu plan."
        }
        if text.contains("iol_allow_orders") { return "Esta cuenta permite consultar, pero todavía no enviar órdenes." }
        if text.range(of: #"\b(backend|api|localhost|traceback|mcp|servidor)\b|8766"#, options: .regularExpression) != nil {
            return "No pudimos completar la operación. Actualizá la cuenta e intentá de nuevo. Si el problema continúa, contactá a soporte."
        }
        return raw
    }
}
