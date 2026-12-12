import SwiftUI

@main
struct BrujulaApp: App {
    @StateObject private var account = AccountViewModel(service: Self.makeService())
    @AppStorage(EvaAppearance.storageKey, store: EvaPreferences.store) private var appearance = EvaAppearance.light.rawValue

    private static func makeService() -> any IOLBackendServiceProtocol {
        #if DEBUG
        if ProcessInfo.processInfo.environment["IOL_UI_TESTING"] == "1" { return UnconfiguredBackendService() }
        #endif
        #if targetEnvironment(simulator)
        return HackaiolBackendService()
        #else
        return UnconfiguredBackendService()
        #endif
    }
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            AppView()
                .environmentObject(account)
                .environment(\.locale, Locale(identifier: "es_AR"))
                .task { await account.refresh() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await account.refresh() } }
                }
                .defaultAppStorage(EvaPreferences.store)
                .preferredColorScheme((EvaAppearance(rawValue: appearance) ?? .light).colorScheme)
                .modifier(EvaTestEnvironment())
                .textFieldStyle(EvaTextFieldStyle())
                .groupBoxStyle(EvaGroupBoxStyle())
                .tint(Palette.accent)
        }
    }
}

enum Currency: String, CaseIterable, Identifiable {
    case pesos = "Pesos"
    case dollars = "Dólares"

    var id: Self { self }
    var code: String { self == .pesos ? "ARS" : "USD" }
    var symbol: String { self == .pesos ? "ARS" : "US$" }

}

enum Section: String, CaseIterable {
    case home = "Inicio"
    case explore = "Invertir"
    case portfolio = "Mis inversiones"
    case wallet = "Mi dinero"

    var icon: String {
        switch self {
        case .home: "house"
        case .explore: "waveform.path.ecg"
        case .portfolio: "chart.pie"
        case .wallet: "wallet.bifold"
        }
    }
}

enum Detail: String, Identifiable {
    case profile = "Mi perfil"
    case help = "Ayuda"
    case evolution = "Evolución de mi cuenta"
    case deposit = "Ingresar dinero"
    case withdraw = "Retirar dinero"
    case activity = "Actividad"
    case accounts = "Mis cuentas"
    case walletInfo = "Sobre mi dinero"
    case webinar = "Contenido destacado"
    case radar = "Radar de dólar"

    var id: Self { self }

    var icon: String {
        switch self {
        case .profile: "person.crop.circle"
        case .help: "questionmark.circle"
        case .evolution: "chart.xyaxis.line"
        case .deposit: "arrow.down.to.line"
        case .withdraw: "arrow.up.to.line"
        case .activity: "doc.text"
        case .accounts: "building.columns"
        case .walletInfo: "info.circle"
        case .webinar: "play.rectangle"
        case .radar: "dollarsign.arrow.circlepath"
        }
    }

    func message(currency: Currency, hidden: Bool) -> String {
        switch self {
        case .profile: "Perfil no disponible"
        case .help: "Ayuda"
        case .evolution: "Evolución no disponible"
        case .deposit: "Ingreso de dinero no disponible"
        case .withdraw: "Retiro de dinero no disponible"
        case .activity: "Actividad no disponible"
        case .accounts: "Cuentas no disponibles"
        case .walletInfo: "El disponible es el dinero que podés usar para invertir. El dinero comprometido corresponde a operaciones pendientes."
        case .webinar: "Sin contenido disponible"
        case .radar: "Cotizaciones no disponibles"
        }
    }
}

struct AppView: View {
    @EnvironmentObject private var account: AccountViewModel
    @AppStorage(EvaAppearance.storageKey, store: EvaPreferences.store) private var appearance = EvaAppearance.light.rawValue
    @AppStorage("officialFavoriteProducts") private var savedFavorites = ""
    @AppStorage("hideBalances") private var hideBalances = false
    @State private var section = Section.home
    @State private var homeCurrency = Currency.pesos
    @State private var walletCurrency = Currency.pesos
    @State private var termsExpanded = false
    @State private var detail: Detail?
    @State private var product: Product?
    @State private var showFavorites = false
    @State private var showCopilot = false
    @State private var pendingProduct: Product?
    @State private var search = ""
    @State private var startSearching = false

    private var favorites: Set<String> { Set(savedFavorites.split(separator: ",").map(String.init)) }
    private var activeCurrency: Currency { section == .wallet ? walletCurrency : homeCurrency }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch section {
                case .home:
                    HomeScreen(currency: $homeCurrency, hidden: $hideBalances, showDetail: present) {
                        walletCurrency = $0
                        section = .wallet
                    } openSearch: {
                        openSearch()
                    } openCopilot: {
                        showCopilot = true
                    }
                case .explore:
                    ExploreScreen(search: $search, startSearching: $startSearching) {
                        showFavorites = true
                    } openProduct: { product = $0 }
                case .portfolio:
                    PortfolioScreen { section = .explore }
                case .wallet:
                    WalletScreen(currency: $walletCurrency, hidden: $hideBalances, expanded: $termsExpanded, showDetail: present) {
                        product = Product.funds
                    }
                }
            }
            .frame(maxWidth: 680, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            tabBar
        }
        .background(Palette.canvas.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .sheet(item: $detail) { item in
            Group {
                if item == .radar { RadarScreen() }
                else { DetailScreen(detail: item, currency: activeCurrency, hidden: hideBalances) }
            }
        }
        .sheet(isPresented: $showCopilot) {
            CopilotScreen(hideAmounts: hideBalances)

        }
        .sheet(item: $product) { item in
            Group {
                if item.id == "mep" { RadarScreen() }
                else { ProductScreen(product: item, favorited: favorites.contains(item.id)) { toggleFavorite(item) } }
            }
        }
        .sheet(isPresented: $showFavorites, onDismiss: openPendingProduct) {
            FavoritesScreen(products: Product.catalog.filter { favorites.contains($0.id) }) { item in
                pendingProduct = item
                showFavorites = false
            }

        }
    }

    private func openPendingProduct() {
        product = pendingProduct
        pendingProduct = nil
    }

    private func present(_ item: Detail) { detail = item }

    private func openSearch() {
        startSearching = true
        section = .explore
    }

    private func toggleFavorite(_ item: Product) {
        var updated = favorites
        if updated.remove(item.id) == nil { updated.insert(item.id) }
        savedFavorites = updated.sorted().joined(separator: ",")
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { present(.profile) } label: {
                ZStack {
                    Circle().fill(Palette.navy)
                    (Text("i").foregroundColor(Palette.mint) + Text("OL").foregroundColor(.white))
                        .font(.system(size: 17, weight: .heavy))
                }
                .frame(width: 44, height: 44)
                .overlay { Circle().stroke(.white.opacity(0.25), lineWidth: 1.5) }
            }.buttonStyle(.plain).accessibilityLabel("Mi perfil").accessibilityIdentifier("header.profile")
            VStack(alignment: .leading, spacing: 4) {
                Text("BRÚJULA").font(.system(.title3, weight: .heavy)).tracking(2).lineLimit(1).minimumScaleFactor(0.65)
                Text(section.rawValue.uppercased())
                    .font(.system(.caption2, design: .monospaced, weight: .medium)).tracking(1)
                    .foregroundStyle(.white.opacity(0.8))
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button {
                appearance = appearance == EvaAppearance.light.rawValue ? EvaAppearance.dark.rawValue : EvaAppearance.light.rawValue
            } label: {
                Image(systemName: appearance == EvaAppearance.dark.rawValue ? "sun.max" : "moon")
                    .font(.system(size: 19, weight: .medium)).frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(appearance == EvaAppearance.dark.rawValue ? "Activar modo claro" : "Activar modo oscuro")
            .accessibilityIdentifier("theme.toggle")
            Button { present(headerDetail) } label: {
                Image(systemName: headerDetail.icon)
                    .font(.system(size: 21)).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain).accessibilityLabel(headerDetail.rawValue)
            .accessibilityIdentifier("header.help")
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(maxWidth: 680).frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background { Palette.header.ignoresSafeArea(edges: .top) }
    }

    private var headerDetail: Detail {
        switch section {
        case .portfolio: .activity
        case .wallet: .walletInfo
        default: .help
        }
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
            tabButton(.home)
            tabButton(.explore)
            copilotButton
            tabButton(.portfolio)
            tabButton(.wallet)
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 3)
        .frame(maxWidth: 680).frame(maxWidth: .infinity)
        .background {
            Palette.paper.overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func tabButton(_ tab: Section) -> some View {
        Button { section = tab } label: {
            VStack(spacing: 5) {
                Image(systemName: tab.icon).font(.system(size: 20, weight: .medium)).frame(height: 23)
                Text(tab == .portfolio ? "Cartera" : tab == .wallet ? "Dinero" : tab.rawValue)
                    .font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .foregroundStyle(section == tab ? Palette.accent : Palette.muted)
            .frame(maxWidth: .infinity, minHeight: 53)
            .background(section == tab ? Palette.lavender : .clear, in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(section == tab ? .isSelected : [])
        .accessibilityIdentifier("tab.\(tab.icon)")
    }

    private var copilotButton: some View {
        Button { showCopilot = true } label: {
            VStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 40, height: 30)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 9))
                Text("Copiloto").font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .foregroundStyle(Palette.accent).lineLimit(1).minimumScaleFactor(0.7)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }.frame(maxWidth: .infinity, minHeight: 53)
        }
        .buttonStyle(.plain).accessibilityLabel("IOL Copiloto").accessibilityIdentifier("tab.copilot")
    }

}

extension View {
    func panel(fill: Color = Palette.paper, radius: CGFloat = 16, shadow: Bool = true) -> some View {
        modifier(EvaPanelModifier(fill: fill, radius: radius, shadow: shadow))
    }
}

struct ContentColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .defaultScrollAnchor(.top)
    }
}

struct Heading: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(.title3, weight: .bold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyPanel: View {
    let icon: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .medium))
                .frame(width: 56, height: 56)
                .background(Palette.mist, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            Text(title).font(.system(.headline, weight: .semibold))
            if let message {
                Text(message).foregroundStyle(Palette.muted)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .panel()
    }
}

struct DetailScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    let detail: Detail
    let currency: Currency
    let hidden: Bool

    var body: some View {
        SheetScaffold(title: detail.rawValue) {
            if detail == .help || detail == .profile {
                BackendStatus()
            }
            if detail == .activity {
                AccountOperations(hidden: hidden)
            } else if detail == .evolution, let data = account.overview {
                SimulatorHoldings(positions: data.positions, hidden: hidden)
            } else {
                EmptyPanel(icon: detail.icon, title: detail.message(currency: currency, hidden: hidden))
            }

        }
    }
}

struct SheetScaffold<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Heading(title)
                Spacer(minLength: 8)
                Button("Listo") { dismiss() }
                    .accessibilityIdentifier("sheet.close")
                    .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .background(Palette.mist)
            Rectangle().fill(Palette.line).frame(height: 1)
            ContentColumn { content }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.canvas.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .modifier(EvaTestEnvironment())
    }
}
