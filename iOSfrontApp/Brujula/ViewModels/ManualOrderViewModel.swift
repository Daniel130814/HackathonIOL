import SwiftUI

@MainActor
final class ManualOrderViewModel: ObservableObject {
    @Published var symbol = ""
    @Published var side = OrderSide.buy
    @Published var useQuantity = false
    @Published var size = ""
    @Published var limit = ""
    @Published var reviewed: ReviewedOperationProposal?
    @Published private(set) var result: SimulatorRun?
    @Published private(set) var error: String?
    @Published private(set) var reviewing = false
    @Published private(set) var executing = false
    @Published private(set) var executionAttempted = false

    init(symbol: String = "") { self.symbol = symbol }

    var input: ManualOrderInput? {
        guard let size = decimalInput(size), size > 0 else { return nil }
        let limitText = limit.trimmingCharacters(in: .whitespacesAndNewlines)
        let price = limitText.isEmpty ? nil : decimalInput(limitText)
        guard limitText.isEmpty || (price ?? 0) > 0 else { return nil }
        let draft = ManualOrderInput(symbol: symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                                     side: side, amount: useQuantity ? nil : size,
                                     quantity: useQuantity ? size : nil, limitPrice: price)
        return draft.isValid ? draft : nil
    }

    func review(using service: any IOLBackendServiceProtocol) async {
        guard !reviewing, !executing, let input else { return }
        reviewing = true
        error = nil
        result = nil
        executionAttempted = false
        defer { reviewing = false }
        do { reviewed = try await service.proposeManual(input) }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    func execute(_ proposal: ReviewedOperationProposal, acknowledged: Bool,
                 using service: any IOLBackendServiceProtocol) async {
        guard acknowledged, !executionAttempted, !executing, proposal.proposal.allowsExecution,
              !proposal.isExpired else { return }
        executing = true
        executionAttempted = true
        error = nil
        defer { executing = false }
        do { result = try await service.executeProposal(proposal, acknowledged: acknowledged) }
        catch {
            self.error = error.localizedDescription + " Consultá Actividad antes de volver a enviar una orden."
        }
    }

    func reviewFX(_ input: FXOrderInput, using service: any IOLBackendServiceProtocol) async {
        guard !reviewing, !executing, input.isValid else { return }
        reviewing = true
        error = nil
        result = nil
        executionAttempted = false
        defer { reviewing = false }
        do { reviewed = try await service.proposeFX(input) }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}
