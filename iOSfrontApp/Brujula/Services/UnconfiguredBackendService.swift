import Foundation

/// Empty provider until the official backend is configured. It supplies no account or market data.
struct UnconfiguredBackendService: IOLBackendServiceProtocol {
    private var unavailable: BackendFailure { BackendFailure(message: "Datos no disponibles.") }

    func mode() async throws -> BackendMode { .unconfigured }
    func dashboard() async throws -> DashboardSnapshot { throw unavailable }
    func quotes() async throws -> [AssetQuote] { [] }
    func catalog() async throws -> [CatalogInstrument] { [] }
    func packs() async throws -> [InvestmentPack] { [] }
    func funds() async throws -> [Fund] { [] }
    func caucionRates() async throws -> [CaucionRate] { [] }
    func declaration(_ symbol: String) async throws -> Declaration { throw unavailable }
    func acceptDeclaration(_ symbol: String) async throws { throw unavailable }
    func detail(_ symbol: String) async throws -> AssetDetail { throw unavailable }
    func validate(_ order: OrderDraft) async throws -> OrderEstimate { throw unavailable }
    func place(_ reviewed: ReviewedOrder) async throws -> OrderReceipt { throw unavailable }
    func preview(_ input: CopilotRequest) async throws -> CopilotPreview { throw unavailable }
    func validateProposal(_ id: String) async throws -> CopilotValidation { throw unavailable }
}
