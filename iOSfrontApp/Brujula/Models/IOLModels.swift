import Foundation

enum BackendMode: String, Decodable {
    case unconfigured
    case live = "mcp_iol"
}

struct CashBalance: Decodable {
    let available: [String: [String: Double]]
    let reserved: [String: Double]
    let caucionArs: Double
}

struct Holding: Decodable, Identifiable {
    let symbol, currency: String
    let category: String?
    let quantity, averagePrice, price, valuation, gain, returnPercent: Double
    var id: String { symbol }
}

struct Portfolio: Decodable {
    let totalArs, totalUsd, exchangeRate: Double
    let positions: [Holding]
}

struct AccountActivity: Decodable, Identifiable {
    let id, date, kind, symbol, currency: String
    let amount: Double
    let orderId: String?
}

struct ProtectionRule: Decodable, Identifiable {
    let id, symbol, type: String
    let quantity: Int
    let triggerPrice: Double
}

struct DashboardSnapshot: Decodable {
    struct Activity: Decodable { let activities: [AccountActivity] }
    struct Protection: Decodable { let rules: [ProtectionRule] }
    struct Valuation: Decodable { let date: String; let value: Double }
    let evolution: [Valuation]?
    let balance: CashBalance
    let portfolio: Portfolio
    let activity: Activity
    let protection: Protection
}

struct BookLevel: Decodable {
    let price: Double
    let size: Int
}

struct AssetQuote: Decodable, Identifiable {
    let symbol, name, currency, date: String
    let price, changePercent: Double
    let volume: Int
    let category, source: String
    let priceDivisor: Int
    let tradable: Bool
    let bids, asks: [BookLevel]
    var id: String { symbol }
}

struct CatalogInstrument: Decodable, Identifiable {
    let symbol, name, currency, category, source: String
    let price, changePercent: Double?
    let tradable: Bool
    var id: String { symbol }
}

struct AssetDetail: Decodable {
    struct Info: Decodable {
        let symbol, name, market, type, currency: String
        let lotSize, priceDivisor: Int
        let source: String
        let tradable: Bool
        let relatedSymbols: [String]
    }
    struct Bar: Decodable, Identifiable {
        let date: String
        let open, high, low, close: Double
        let volume: Int
        var id: String { date }
    }
    struct Dividend: Decodable, Identifiable {
        let exDate, paymentDate, currency: String
        let amount: Double
        var id: String { exDate }
    }
    let info: Info
    let quote: AssetQuote
    let bars: [Bar]
    let events: [Dividend]
}

enum OrderSide: String, Codable, CaseIterable {
    case buy, sell
    var label: String { self == .buy ? "Compra" : "Venta" }
}

struct OrderDraft: Codable, Equatable {
    let symbol: String
    let side: OrderSide
    let quantity: Int
    var limitPrice: Double?
}

struct OrderEstimate: Decodable {
    let symbol, currency, expectedStatus: String
    let side: OrderSide
    let quantity: Int
    let price, gross, commission, tax, total: Double
    let requiresDdjj: Bool
}

struct ReviewedOrder: Identifiable {
    let id = UUID()
    let draft: OrderDraft
    let estimate: OrderEstimate
}

struct OrderReceipt: Decodable {
    let orderId, status: String
}

func currencyText(_ value: Double, _ code: String) -> String {
    (code == "ARS" ? "ARS " : "US$ ") + value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "es_AR")))
}

func decimalInput(_ value: String) -> Double? {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let localized = text.contains(",") || text.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil
    let normalized = localized ? text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : text
    guard let number = Double(normalized), number.isFinite else { return nil }
    return number
}

enum CopilotMode: String, CaseIterable, Identifiable, Codable {
    case monthly, purchase, liquidity

    var id: Self { self }

    var title: String {
        switch self {
        case .monthly: "Aporte mensual"
        case .purchase: "Compra puntual"
        case .liquidity: "Plata quieta"
        }
    }
}

struct CopilotRequest: Encodable {
    let mode: CopilotMode
    var amount: Double?
    var allocations: [MonthlyAllocation]?
    var targets: [MonthlyAllocation]?
    var firstPercent: Double?
    var spyPercent: Double?
    var symbol: String?
    var quantity: Int?
    var limitPrice: Double?
    var simulateIncome: Bool?
    var destination: String?
    var contributionId: String?
}

struct CopilotPreview: Decodable {
    struct Quote: Decodable, Identifiable {
        let symbol: String
        let source: String
        let unitPriceArs: Double
        let priceType: String
        let timestamp: String?

        var id: String { symbol }
        var sourceLabel: String {
            switch source {
            case "mcp_iol": "MCP oficial de IOL"
            default: "Foto de mercado"
            }
        }
    }

    struct Order: Decodable, Identifiable {
        let symbol: String
        let units: Int
        let pricePerLotArs: Double
        let validatedCostArs: Double
        var id: String { symbol }
    }

    struct Sweep: Decodable {
        let amountArs: Double
        let destination: String?
        let days: Int
        let netArs: Double
        let tnaPct: Double?
        let notes: [String]

        var label: String {
            switch destination {
            case "CAUCION": "Caución"
            default: destination ?? "Sin colocación"
            }
        }
    }

    struct Risk: Decodable {
        struct Warning: Decodable, Identifiable {
            let id: String
            let titulo: String
            let level: String
            let text: String
        }

        let semaforo: String
        let warnings: [Warning]
        let devilsQuestion: String
        let dictamen: String

        var levelLabel: String {
            switch semaforo {
            case "LOW": "Riesgo bajo"
            case "MEDIUM": "Revisar"
            case "HIGH": "Riesgo alto"
            default: semaforo
            }
        }
    }

    struct Protection: Decodable {
        struct Trigger: Decodable {
            let precio: Double
            let distanciaPct: Double
        }

        let stopLoss: Trigger
        let takeProfit: Trigger
        let metodo: String
    }

    struct Comparison: Decodable {
        struct Destination: Decodable { let label, source: String; let tna, net: Double? }
        let caucion, fund: Destination
        let days: Int
    }
    let comparison: Comparison?
    let simulatedIncomeArs: Double?
    let inputArs: Double
    let investedArs: Double
    let projectedArs: Double
    let workingPercent: Double
    let orders: [Order]
    let planNotes: [String]
    let sweep: Sweep
    let risk: Risk
    let protection: Protection?
    let marketDate: String
    let scenarioDate: String
    let rateSource: String
    let mcpSource: String?
    let quotes: [Quote]?
    let validationId: String?
}

struct CopilotValidation: Decodable {
    struct Item: Decodable, Identifiable {
        let label: String
        let tool: String
        let status: String
        let totalArs: Double?
        let orderPreview: OrderEstimate?
        let message: String?

        var id: String { tool + label }
        var statusLabel: String {
            switch status {
            case "valid": "Validada"
            case "requires_ddjj": "Requiere declaración jurada"
            case "rejected": "Validación rechazada"
            default: "Validación no disponible"
            }
        }
    }

    let source: String
    let items: [Item]
}


struct InvestmentPack: Decodable, Identifiable {
    let id, name, window, source, legend: String
    let targets: [MonthlyAllocation]
    let monthChangePercent: Double
}

struct Fund: Decodable, Identifiable {
    let symbol, name, currency, grupoPlataQuieta, tnaVentana: String
    let tnaImplicitaPct, variacionVentanaPct: Double?
    var id: String { symbol }

    var rateText: String {
        if grupoPlataQuieta == "variable" {
            return variacionVentanaPct.map { "Variación del último mes " + $0.formatted(.number.locale(Locale(identifier: "es_AR"))) + "%" } ?? "Sin dato de variación"
        }
        return tnaImplicitaPct.map { "TNA estimada " + $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "es_AR"))) + "%" } ?? "Sin dato de tasa"
    }
    var notice: String? {
        switch grupoPlataQuieta {
        case "renta_fija": "La cuotaparte puede bajar"
        case "variable": "No es para plata que vas a necesitar pronto"
        case "usd": "Se suscribe en dólares"
        default: nil
        }
    }
}

struct CaucionRate: Decodable {
    let days: Int
    let dueDate, source: String
    let rate, minAmount: Double
}

struct Declaration: Decodable, Identifiable {
    let symbol, text: String
    let required, accepted: Bool
    var id: String { symbol }
}


func numberText(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es_AR")))
}
