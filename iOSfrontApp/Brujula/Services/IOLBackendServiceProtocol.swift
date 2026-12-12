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
}

struct BackendFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

