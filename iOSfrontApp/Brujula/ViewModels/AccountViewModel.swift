import SwiftUI

@MainActor
final class AccountViewModel: ObservableObject {
    let service: any IOLBackendServiceProtocol
    @Published private(set) var mode: BackendMode = .unconfigured
    @Published private(set) var snapshot: DashboardSnapshot?
    @Published private(set) var funds: [Fund] = []
    @Published private(set) var caucionRates: [CaucionRate] = []
    @Published private(set) var packs: [InvestmentPack] = []
    @Published private(set) var catalog: [CatalogInstrument] = []
    @Published private(set) var favoriteSymbols: Set<String>
    @Published private(set) var quotes: [AssetQuote] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    private var revision = 0

    init(service: any IOLBackendServiceProtocol) {
        self.service = service
        favoriteSymbols = Set(UserDefaults.standard.stringArray(forKey: "officialFavoriteAssets") ?? [])
    }

    func toggleFavorite(_ symbol: String) {
        if favoriteSymbols.remove(symbol) == nil { favoriteSymbols.insert(symbol) }
        UserDefaults.standard.set(favoriteSymbols.sorted(), forKey: "officialFavoriteAssets")
    }

    func refresh() async {
        revision += 1
        let current = revision
        loading = true
        defer { if revision == current { loading = false } }
        do {
            let active = try await service.mode()
            guard revision == current else { return }
            mode = active
            if active == .unconfigured {
                quotes = []
                snapshot = nil
                catalog = []
                packs = []
                funds = []
                caucionRates = []
                error = nil
                return
            }
            async let account = service.dashboard()
            async let market = service.quotes()
            async let instruments = service.catalog()
            async let templates = service.packs()
            async let funds = service.funds()
            async let rates = service.caucionRates()
            let values = try await (account, market, instruments, templates, funds, rates)
            guard revision == current else { return }
            snapshot = values.0
            quotes = values.1
            catalog = values.2
            packs = values.3
            self.funds = values.4
            caucionRates = values.5
            error = nil
        } catch {
            if revision == current && !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func place(_ order: ReviewedOrder) async throws -> OrderReceipt {
        let receipt = try await service.place(order)
        await refresh()
        return receipt
    }
}

@MainActor
final class AssetViewModel: ObservableObject {
    let symbol: String
    let service: any IOLBackendServiceProtocol
    @Published private(set) var detail: AssetDetail?
    @Published var reviewed: ReviewedOrder?
    @Published var receipt: OrderReceipt?
    @Published var error: String?
    @Published private(set) var busy = false

    init(symbol: String, service: any IOLBackendServiceProtocol) {
        self.symbol = symbol
        self.service = service
    }

    func load() async {
        do {
            detail = try await service.detail(symbol)
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func validate(side: OrderSide, quantity: String, limit: String) async {
        guard !busy else { return }
        error = nil
        receipt = nil
        guard let units = Int(quantity), units > 0 else {
            error = "Ingresá una cantidad entera mayor a cero."
            return
        }
        let price = decimalInput(limit)
        guard limit.isEmpty || (price ?? 0) > 0 else {
            error = "Revisá el precio límite."
            return
        }
        busy = true
        defer { busy = false }
        do {
            let draft = OrderDraft(symbol: symbol, side: side, quantity: units, limitPrice: price)
            reviewed = ReviewedOrder(draft: draft, estimate: try await service.validate(draft))
        } catch { self.error = error.localizedDescription }
    }
}

struct BackendStatus: View {
    @EnvironmentObject private var account: AccountViewModel

    var body: some View {
        if let error = account.error {
            VStack(alignment: .leading, spacing: 6) {
                Label(error, systemImage: "exclamationmark.circle")
                Button("Reintentar") { Task { await account.refresh() } }
                    .disabled(account.loading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if account.mode == .unconfigured {
            Label("Datos no disponibles", systemImage: "info.circle")
                .font(.subheadline).padding(8)
        } else if account.loading {
            ProgressView("Cargando cuenta…").padding()
        }
    }
}
