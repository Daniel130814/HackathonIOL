import SwiftUI

@MainActor
final class AccountViewModel: ObservableObject {
    let service: any IOLBackendServiceProtocol
    @Published private(set) var mode: BackendMode = .unconfigured
    @Published private(set) var snapshot: DashboardSnapshot?
    @Published private(set) var overview: SimulatorOverview?
    @Published private(set) var market: MarketSnapshot?
    @Published private(set) var marketLoading = false
    @Published private(set) var marketError: String?
    var ordersEnabled: Bool { mode == .live && overview?.ordersEnabled == true }
    @Published private(set) var funds: [Fund] = []
    @Published private(set) var caucionRates: [CaucionRate] = []
    @Published private(set) var packs: [InvestmentPack] = []
    @Published private(set) var catalog: [CatalogInstrument] = []
    @Published private(set) var favoriteSymbols: Set<String>
    @Published private(set) var quotes: [AssetQuote] = []
    @Published private(set) var error: String?
    @Published private(set) var loading = false
    private var revision = 0
    private var marketRevision = 0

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
                overview = nil
                clearMarket()
                catalog = []
                packs = []
                funds = []
                caucionRates = []
                error = nil
                return
            }
            let data = try await service.overview()
            guard revision == current else { return }
            overview = data
            snapshot = nil
            quotes = []
            catalog = []
            packs = []
            funds = []
            caucionRates = []
            error = nil
        } catch {
            if revision == current && !Task.isCancelled {
                self.error = error.localizedDescription
                mode = .unconfigured
                overview = nil
                clearMarket()
                snapshot = nil
                quotes = []
                catalog = []
                packs = []
                funds = []
                caucionRates = []
            }
        }
    }

    func cancelOrder(_ id: String) async throws -> SimulatorCancellation {
        let result = try await service.cancelOrder(id)
        await refresh()
        return result
    }

    func closeRun(_ id: String) async throws -> SimulatorRun {
        let result = try await service.closeRun(id)
        await refresh()
        return result
    }

    func refreshMarket(force: Bool = false) async {
        guard mode == .live, !marketLoading else { return }
        marketRevision += 1
        let current = marketRevision
        marketLoading = true
        defer { if marketRevision == current { marketLoading = false } }
        do {
            let data = try await service.marketMovers(force: force)
            try Task.checkCancellation()
            guard marketRevision == current, mode == .live else { return }
            market = data
            marketError = nil
        } catch {
            if marketRevision == current && !Task.isCancelled {
                market = nil
                marketError = error.localizedDescription
            }
        }
    }

    private func clearMarket() {
        marketRevision += 1
        market = nil
        marketError = nil
        marketLoading = false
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
        Group {
            if account.loading {
                HStack(spacing: 10) {
                    ProgressView().tint(Palette.accent)
                    EvaEyebrow("Consultando la cuenta")
                    Spacer()
                }.padding(13).panel(fill: Palette.mist, shadow: false)
            } else if let error = account.error {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.danger)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Sin conexión").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.danger)
                        Text(error).font(.caption).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                        Button("Reintentar") { Task { await account.refresh() } }
                            .font(.system(.caption, design: .monospaced, weight: .semibold))
                            .frame(minHeight: 34).accessibilityIdentifier("connection.retry")
                    }
                    Spacer(minLength: 0)
                }.padding(13)
                    .background(Palette.dangerSurface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Palette.danger.opacity(0.3), lineWidth: 1) }
            } else if account.mode == .unconfigured {
                HStack(spacing: 9) {
                    Image(systemName: "circle.dotted").foregroundStyle(Palette.muted)
                    EvaEyebrow("Sin datos de cuenta")
                    Spacer(minLength: 0)
                }.padding(12).panel(fill: Palette.mist, shadow: false)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.positive)
                    EvaEyebrow("Cuenta conectada")
                    Spacer(minLength: 0)
                    EvaBadge(text: account.ordersEnabled ? "Operaciones" : "Solo lectura", tone: account.ordersEnabled ? .positive : .neutral)
                }.padding(12).panel(fill: Palette.mist, shadow: false)
            }
        }.accessibilityIdentifier("connection.status")
    }
}
