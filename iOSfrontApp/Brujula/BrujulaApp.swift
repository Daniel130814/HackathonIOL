import SwiftUI

@main
struct BrujulaApp: App {
    @StateObject private var account = AccountViewModel(service: UnconfiguredBackendService())

    var body: some Scene {
        WindowGroup {
            AppView()
                .environmentObject(account)
                .environment(\.locale, Locale(identifier: "es_AR"))
                .task { await account.refresh() }
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}

enum Palette {
    static let ink = Color(red: 0.03, green: 0.03, blue: 0.25)
    static let muted = Color(red: 0.33, green: 0.34, blue: 0.52)
    static let canvas = Color(white: 0.995)
    static let paper = Color.white
    static let line = Color(red: 0.85, green: 0.87, blue: 0.89)
    static let accent = Color(red: 0.38, green: 0.20, blue: 1)
    static let violet = Color(red: 0.38, green: 0.22, blue: 0.96)
    static let lavender = Color(red: 0.87, green: 0.85, blue: 0.99)
    static let mist = Color(red: 0.95, green: 0.95, blue: 1)
    static let tabSurface = Color(white: 0.965)
    static let inactive = Color(white: 0.59)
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
        }
    }
}

struct AppView: View {
    @EnvironmentObject private var account: AccountViewModel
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
            .frame(maxWidth: 540, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
            tabBar
        }
        .background(Palette.canvas.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .sheet(item: $detail) { item in
            DetailScreen(detail: item, currency: activeCurrency, hidden: hideBalances)
                .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showCopilot) {
            CopilotScreen(hideAmounts: hideBalances)
                .preferredColorScheme(.light)
        }
        .sheet(item: $product) { item in
            ProductScreen(product: item, favorited: favorites.contains(item.id)) { toggleFavorite(item) }
                .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showFavorites, onDismiss: openPendingProduct) {
            FavoritesScreen(products: Product.catalog.filter { favorites.contains($0.id) }) { item in
                pendingProduct = item
                showFavorites = false
            }
            .preferredColorScheme(.light)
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
        ZStack {
            if section == .home {
                HStack(spacing: 12) {
                    Button { present(.profile) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(Palette.accent)
                                .frame(width: 38, height: 38)
                                .background(.white, in: Circle())
                            Text("Mi perfil").font(.headline.weight(.medium))
                            Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mi perfil")
                    Spacer(minLength: 8)
                    headerButton("Ayuda", icon: "questionmark.circle", detail: .help, showsTitle: true)
                }
            } else {
                Text(section == .explore ? "¿En qué querés invertir?" : section.rawValue)
                    .font(.headline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 70)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 4) {
                    Spacer()
                    if section == .wallet {
                        headerButton("Información sobre mi dinero", icon: "info.circle", detail: .walletInfo)
                    }
                    if section == .portfolio {
                        headerButton("Actividad", icon: "doc.text", detail: .activity)
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 21))
                            .foregroundStyle(.white.opacity(0.48))
                            .frame(width: 36)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
        .frame(minHeight: section == .home ? 61 : 37)
        .padding(.horizontal, 16)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background { Palette.violet.ignoresSafeArea(edges: .top) }
    }

    private func headerButton(_ label: String, icon: String, detail: Detail, showsTitle: Bool = false) -> some View {
        Button { present(detail) } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 24))
                if showsTitle { Text(label).font(.headline.weight(.medium)) }
            }
            .frame(minWidth: 40, minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabButton(.home)
            tabButton(.explore)
            copilotButton
            tabButton(.portfolio)
            tabButton(.wallet)
        }
        .frame(minHeight: 51)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .background {
            Palette.tabSurface
                .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 0.5) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func tabButton(_ tab: Section) -> some View {
        Button {
            section = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.icon).font(.system(size: 21, weight: .medium))
                    .frame(height: 22)
                Text(tab.rawValue)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            .foregroundStyle(section == tab ? Palette.accent : Palette.inactive)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == tab ? .isSelected : [])
        .accessibilityIdentifier("tab.\(tab.icon)")
    }

    private var copilotButton: some View {
        Button {
            showCopilot = true
        } label: {
            Image("IOLMark")
                .resizable()
                .scaledToFill()
                .frame(width: 50, height: 50)
                .clipShape(Circle())
                .padding(6)
                .background(Palette.paper, in: Circle())
                .frame(width: 64, height: 50)
                .offset(y: -2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("IOL Copiloto")
        .accessibilityIdentifier("tab.copilot")
    }
}

extension View {
    func panel(fill: Color = Palette.paper, radius: CGFloat = 12, shadow: Bool = true) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius)
                .fill(fill)
                .shadow(color: shadow ? .black.opacity(0.12) : .clear, radius: 7, y: 3)
        }
    }
}

struct ContentColumn<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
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
            .font(.title2.weight(.medium))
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
            Text(title).font(.system(.title3, design: .serif, weight: .bold))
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
            if detail == .activity, let snapshot = account.snapshot {
                ActivityRows(activities: snapshot.activity.activities, hidden: hidden)
            } else if detail == .evolution, let snapshot = account.snapshot {
                HoldingsRows(positions: snapshot.portfolio.positions, hidden: hidden)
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
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            ContentColumn { content }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.canvas.ignoresSafeArea())
        .presentationDragIndicator(.visible)
    }
}
