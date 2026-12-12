import SwiftUI

@MainActor
final class CopilotViewModel: ObservableObject {
    @Published private(set) var allocations: [MonthlyAllocation] = []
    private(set) var lastRequest: CopilotRequest?
    @Published var result: CopilotPreview?
    @Published var validation: CopilotValidation?
    @Published var failure: String?
    @Published var validationFailure: String?
    @Published private(set) var isLoading = false
    @Published private(set) var validating = false

    var allocatedPercent: Int { allocations.reduce(0) { $0 + $1.percent } }

    func maximumPercent(for symbol: String) -> Int {
        100 - allocations.filter { $0.symbol != symbol && $0.locked }.reduce(0) { $0 + $1.percent }
    }

    func addAllocation(_ symbol: String) { allocations = Allocation.adding(symbol, to: allocations) }
    func setPercent(_ percent: Int, for symbol: String) {
        guard let index = allocations.firstIndex(where: { $0.symbol == symbol }) else { return }
        allocations = Allocation.setting(allocations, at: index, to: percent)
    }
    func removeAllocation(_ symbol: String) { allocations = Allocation.removing(symbol, from: allocations) }
    func usePack(_ pack: InvestmentPack) {
        let percentages = Allocation.scale(pack.targets.map(\.percent), to: 100)
        allocations = zip(pack.targets, percentages).map { MonthlyAllocation(symbol: $0.0.symbol, percent: $0.1) }
        failure = nil
    }

    func equalize() { allocations = Allocation.equalizing(allocations) }
    func toggleLock(_ symbol: String) {
        guard let index = allocations.firstIndex(where: { $0.symbol == symbol }) else { return }
        allocations[index].locked.toggle()
    }

    func estimate(_ input: CopilotRequest, using service: any IOLBackendServiceProtocol) async {
        guard !isLoading else { return }
        failure = nil
        validation = nil
        validationFailure = nil
        lastRequest = input
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await service.preview(input)
            try Task.checkCancellation()
            result = response
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    func validate(_ id: String, using service: any IOLBackendServiceProtocol) async {
        guard !validating else { return }
        validating = true
        validationFailure = nil
        validation = nil
        defer { validating = false }
        do {
            let response = try await service.validateProposal(id)
            try Task.checkCancellation()
            validation = response
        } catch {
            if !Task.isCancelled { validationFailure = error.localizedDescription }
        }
    }

    func edit() {
        result = nil
        validation = nil
        validationFailure = nil
    }
}
