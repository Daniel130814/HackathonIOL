import Foundation

@main
struct FrontendChecks {
    static func main() async throws {
        let service = UnconfiguredBackendService()
        let mode = try await service.mode()
        precondition(mode == .unconfigured)
        let quotes = try await service.quotes()
        let catalog = try await service.catalog()
        let packs = try await service.packs()
        let funds = try await service.funds()
        let rates = try await service.caucionRates()
        precondition(quotes.isEmpty && catalog.isEmpty && packs.isEmpty && funds.isEmpty && rates.isEmpty)

        // Missing account data must remain unavailable rather than invent a zero balance.
        do {
            _ = try await service.dashboard()
            preconditionFailure("No debe generar datos de cuenta")
        } catch is BackendFailure {}

        // Forms must never obtain locally generated calculations or valid proposals.
        do {
            _ = try await service.preview(.init(mode: .monthly))
            preconditionFailure("No debe generar resultados")
        } catch is BackendFailure {}
        do {
            _ = try await service.validateProposal("")
            preconditionFailure("No debe validar propuestas")
        } catch is BackendFailure {}
        do {
            try await service.acceptDeclaration("")
            preconditionFailure("No debe aceptar declaraciones")
        } catch is BackendFailure {}
        print("Frontend vacío: sin datos precargados ni resultados locales OK")
    }
}
