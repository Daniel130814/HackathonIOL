import Foundation

protocol IOLBackendServiceProtocol {
    func mode() async throws -> BackendMode
    func dashboard() async throws -> DashboardSnapshot
    func quotes() async throws -> [AssetQuote]
    func catalog() async throws -> [CatalogInstrument]
    func packs() async throws -> [InvestmentPack]
    func funds() async throws -> [Fund]
    func caucionRates() async throws -> [CaucionRate]
    func declaration(_ symbol: String) async throws -> Declaration
    func acceptDeclaration(_ symbol: String) async throws
    func detail(_ symbol: String) async throws -> AssetDetail
    func validate(_ order: OrderDraft) async throws -> OrderEstimate
    func place(_ reviewed: ReviewedOrder) async throws -> OrderReceipt
    func preview(_ input: CopilotRequest) async throws -> CopilotPreview
    func validateProposal(_ id: String) async throws -> CopilotValidation
    func overview() async throws -> SimulatorOverview
    func proposeManual(_ input: ManualOrderInput) async throws -> ReviewedOperationProposal
    func executeProposal(_ reviewed: ReviewedOperationProposal, acknowledged: Bool) async throws -> SimulatorRun
    func cancelOrder(_ id: String) async throws -> SimulatorCancellation
    func marketMovers(force: Bool) async throws -> MarketSnapshot
    func radar(force: Bool) async throws -> RadarSnapshot
    func proposeFX(_ input: FXOrderInput) async throws -> ReviewedOperationProposal
    func closeRun(_ id: String) async throws -> SimulatorRun
}

extension IOLBackendServiceProtocol {
    func marketMovers(force: Bool) async throws -> MarketSnapshot { throw BackendFailure(message: "Datos no disponibles.") }
    func radar(force: Bool) async throws -> RadarSnapshot { throw BackendFailure(message: "Datos no disponibles.") }
    func proposeFX(_ input: FXOrderInput) async throws -> ReviewedOperationProposal { throw BackendFailure(message: "Operación no disponible.") }
    func closeRun(_ id: String) async throws -> SimulatorRun { throw BackendFailure(message: "Operación no disponible.") }
    func overview() async throws -> SimulatorOverview { throw BackendFailure(message: "Datos no disponibles.") }
    func proposeManual(_ input: ManualOrderInput) async throws -> ReviewedOperationProposal { throw BackendFailure(message: "Datos no disponibles.") }
    func executeProposal(_ reviewed: ReviewedOperationProposal, acknowledged: Bool) async throws -> SimulatorRun { throw BackendFailure(message: "Operación no disponible.") }
    func cancelOrder(_ id: String) async throws -> SimulatorCancellation { throw BackendFailure(message: "Operación no disponible.") }
}

struct BackendFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

