import SwiftUI

struct Product: Identifiable {
    let id: String
    let title: String
    let icon: String
    let summary: String
    var examples: [String] = []
    var artwork = ""
    var note: String?
    var isNew = false

    static let funds = Product(
        id: "fci", title: "Fondos comunes de inversión", icon: "square.stack.3d.up",
        summary: "Invertí tus ahorros de forma sencilla en fondos diseñados y administrados por expertos.", artwork: "FondosArt"
    )

    static let merval = Product(
        id: "merval", title: "El Merval en un solo activo", icon: "chart.line.uptrend.xyaxis",
        summary: "Explorá instrumentos vinculados al índice Merval.", artwork: "MervalArt"
    )

    static let catalog = [
        Product(id: "letras", title: "Letras", icon: "doc.text",
                summary: "Cubrite de la inflación invirtiendo a corto plazo y a bajo riesgo.", artwork: "LetrasArt"),
        Product(id: "cedears", title: "CEDEARs", icon: "globe.americas",
                summary: "Invertí desde Argentina en empresas de Estados Unidos como Google, Amazon, Apple y más.",
                artwork: "CedearsArt"),
        Product(id: "acciones", title: "Acciones", icon: "chart.bar.xaxis",
                summary: "Sé parte de grandes compañías de Argentina comprando acciones y participá de sus ganancias.",
                artwork: "AccionesArt"),
        Product(id: "opciones", title: "Opciones", icon: "arrow.left.arrow.right",
                summary: "Comprá y vendé derechos sobre activos financieros con fecha de vencimiento y precio de ejercicio definidos.", artwork: "OpcionesArt"),
        Product(id: "cauciones", title: "Cauciones", icon: "calendar.badge.clock",
                summary: "Financiá a corto plazo a otros inversores del mercado y recibí tu inversión más un interés al finalizar el plazo.", artwork: "CaucionesArt"),
        Product(id: "bonos", title: "Bonos", icon: "building.columns",
                summary: "Financiá la deuda de una entidad pública y cobrá una renta fija en un plazo de tiempo.",
                artwork: "BonosArt"),
        funds,
        Product(id: "cheques", title: "Cheques CPD", icon: "signature",
                summary: "Explorá cheques de pago diferido del mercado.", artwork: "ChequesArt"),
        Product(id: "on", title: "Obligaciones negociables", icon: "building.2",
                summary: "Invertí en las principales empresas del país operando en el mercado secundario.", artwork: "ObligacionesArt"),
        Product(id: "portafolio", title: "Portafolio Simple", icon: "briefcase",
                summary: "Son paquetes de inversión, armados por nuestro equipo experto y en los que podés invertir en pesos con un solo click.", artwork: "PortafolioArt"),
        Product(id: "mep", title: "Dólar MEP simple", icon: "dollarsign.arrow.circlepath",
                summary: "Consultá la cotización del dólar MEP.", artwork: "MepArt"),
        Product(id: "licitaciones", title: "Licitaciones", icon: "list.bullet.clipboard",
                summary: "Invertí en activos de las empresas más importantes, a un precio más bajo.", artwork: "LicitacionesArt"),
        merval
    ]

    func matches(_ query: String) -> Bool {
        ([id, title] + examples).contains { $0.localizedStandardContains(query) }
    }
}

struct ExploreScreen: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var account: AccountViewModel
    @Binding var search: String
    @Binding var startSearching: Bool
    let openFavorites: () -> Void
    let openProduct: (Product) -> Void
    @FocusState private var focused: Bool

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: [Product] {
        if query.isEmpty { return Product.catalog.filter { $0.id != Product.merval.id } }
        return Product.catalog.filter { $0.matches(query) }
    }


    var body: some View {
        ContentColumn {
            SearchBox {
                TextField("Buscar por nombre o símbolo", text: $search,
                          prompt: Text("Buscar por nombre o símbolo").foregroundStyle(Palette.muted))
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("market.search")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { focused = false }
                    .focused($focused)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill").padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Borrar búsqueda")
                }
            }

            BackendStatus()
            MarketMoversPanel(query: query)

            if query.isEmpty {
                Button(action: openFavorites) {
                    HStack(spacing: 13) {
                        Image(systemName: "star").font(.system(size: 23)).foregroundStyle(Palette.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Favoritos").font(.headline)
                            Text("Accedé rápido a los activos que más te interesan.")
                                .font(.caption)
                                .foregroundStyle(Palette.muted)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").foregroundStyle(Palette.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .frame(minHeight: 68)
                    .panel(fill: Palette.mist, shadow: false)
                }
                .buttonStyle(.plain)

                Button { openProduct(.merval) } label: {
                    HStack(spacing: 8) {
                        Image("MervalArt")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 49, height: 42)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Text(Product.merval.title).font(.subheadline.weight(.semibold))
                                if Product.merval.isNew { NewBadge(highlight: true) }
                            }
                            Text(Product.merval.summary).font(.caption)
                        }
                        Spacer(minLength: 1)
                        Image(systemName: "chevron.right")
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .frame(minHeight: 71)
                    .background {
                        LinearGradient(colors: [.init(red: 0.44, green: 0.41, blue: 0.98), .init(red: 0.24, green: 0.07, blue: 0.81)],
                                       startPoint: .leading, endPoint: .trailing)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                }
                .buttonStyle(.plain)
            }

            if !results.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 16) {
                    ForEach(results) { item in
                        Button {
                            focused = false
                            openProduct(item)
                        } label: {
                            ProductCard(product: item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("product.\(item.id)")
                    }
                }
            }
        }
        .refreshable {
            await account.refresh()
            await account.refreshMarket(force: true)
        }
        .task(id: account.mode) {
            guard account.mode == .live else { return }
            await account.refreshMarket()
        }
        .onChange(of: startSearching, initial: true) { _, requested in
            guard requested else { return }
            focused = true
            startSearching = false
        }
    }
}

private struct AssetQuoteList: View {
    @EnvironmentObject private var account: AccountViewModel
    @State private var selected: AssetQuote?
    let quotes: [AssetQuote]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(["CEDEAR", "ACCION", "BONO"], id: \.self) { category in
                let quotes = quotes.filter { $0.category == category }
                if !quotes.isEmpty {
                    GroupBox(categoryTitle(category)) { quoteRows(quotes) }
                }
            }
        }
        .sheet(item: $selected) { quote in
            AssetScreen(symbol: quote.symbol, service: account.service)
        }
    }

    private func quoteRows(_ quotes: [AssetQuote]) -> some View {
        VStack {

            ForEach(quotes) { quote in
                Button {
                    selected = quote
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(quote.symbol).font(.headline)
                            Text(quote.name).font(.caption)
                            Text(quote.source).font(.caption2).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(currencyText(quote.price, quote.currency))
                            Text("\(numberText(quote.changePercent))%").font(.caption)
                        }
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .contentShape(Rectangle())
                    .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                if quote.id != quotes.last?.id { Divider() }
            }
        }
    }
}

struct NewBadge: View {
    var highlight = false

    var body: some View {
        Text("¡Nuevo!")
            .font(.system(.caption2, weight: .semibold))
            .foregroundStyle(highlight ? Palette.ink : .white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(highlight ? Color(red: 0, green: 0.96, blue: 0.65) : Palette.accent, in: Capsule())
    }
}

struct ProductCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    let product: Product

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: product.icon)
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(Palette.accent)
                    .frame(width: 42, height: 42)
                    .background(Palette.lavender, in: RoundedRectangle(cornerRadius: 11))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Palette.muted).accessibilityHidden(true)
            }
            Text(product.title).font(.system(.subheadline, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let note = product.note { Text(note).font(.caption).foregroundStyle(Palette.accent) }
            Text(product.summary).font(.caption).foregroundStyle(Palette.muted)
                .lineLimit(dynamicType.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: dynamicType.isAccessibilitySize ? 150 : 180, alignment: .topLeading)
        .panel(shadow: false).contentShape(Rectangle())
    }
}

struct ProductRow: View {
    let product: Product
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: product.icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 39, height: 39)
                    .background(Palette.mist, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.title).font(.subheadline.weight(.semibold))
                    Text(product.summary)
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ProductScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    let product: Product
    let favorited: Bool
    let toggleFavorite: () -> Void

    var body: some View {
        SheetScaffold(title: product.title) {
            EmptyPanel(icon: product.icon, title: product.summary)
            if let kind = ["acciones": "acción", "cedears": "cedear", "bonos": "bono"][product.id] {
                MarketAssetList(rows: (account.market?.rows ?? []).filter { $0.kind == kind }, hidden: false)
            }
            if !product.examples.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Ejemplos de símbolos").font(.headline)
                    ForEach(product.examples, id: \.self) { example in
                        Text(example).font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .panel()
            }
            Button(action: toggleFavorite) {
                Label(favorited ? "Quitar de favoritos" : "Guardar en favoritos",
                      systemImage: favorited ? "star.fill" : "star")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Palette.lavender, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
        }
    }
}

struct FavoritesScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    let products: [Product]
    let openProduct: (Product) -> Void

    var body: some View {
        SheetScaffold(title: "Favoritos") {
            let assets = (account.market?.rows ?? []).filter { account.favoriteSymbols.contains($0.symbol) }
            if !assets.isEmpty { MarketAssetList(rows: assets, hidden: false) }
            if !products.isEmpty {
                VStack(spacing: 0) {
                    ForEach(products) { item in
                        if item.id != products.first?.id {
                            Divider().padding(.leading, 64)
                        }
                        ProductRow(product: item) { openProduct(item) }
                    }
                }
                .panel()
            } else if account.favoriteSymbols.isEmpty && account.error == nil {
                EmptyPanel(icon: "star", title: "Todavía no tenés favoritos",
                           message: "Podés guardar instrumentos desde el catálogo.")
            }
        }
        .refreshable { await account.refreshMarket() }
        .task { await account.refreshMarket() }
    }
}

struct PortfolioScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @AppStorage("hideBalances") private var hidden = false
    let start: () -> Void

    var body: some View {
        ContentColumn {
            VStack(alignment: .leading, spacing: 5) {
                EvaEyebrow("Posiciones y protección")
                Text("Tu cartera").font(.system(.title, weight: .bold)).tracking(-0.8)
            }
            BackendStatus()
            if let data = account.overview {
                SimulatorHoldings(positions: data.positions, hidden: hidden)
                if !data.protections.isEmpty {
                    GroupBox("Protecciones activas") {
                        ForEach(data.protections) { rule in
                            LabeledContent(rule.symbol + (rule.type == "stop_loss" ? " · Stop loss" : " · Take profit"),
                                           value: hidden ? "••••" : numberText(rule.triggerPrice))
                        }
                    }
                }
            } else {
                EmptyPanel(icon: "chart.pie", title: "Sin inversiones para mostrar")
            }
            Button("Explorar inversiones", action: start)
        }
        .refreshable { await account.refresh() }
    }
}

struct AssetScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @StateObject private var model: AssetViewModel
    @State private var side = OrderSide.buy
    @State private var quantity = ""
    @State private var limit = ""

    init(symbol: String, service: any IOLBackendServiceProtocol) {
        _model = StateObject(wrappedValue: AssetViewModel(symbol: symbol, service: service))
    }

    var body: some View {
        SheetScaffold(title: model.symbol) {
            if let detail = model.detail {
                let info = detail.info
                Button { account.toggleFavorite(info.symbol) } label: {
                    Label(account.favoriteSymbols.contains(info.symbol) ? "Quitar de favoritos" : "Guardar en favoritos",
                          systemImage: account.favoriteSymbols.contains(info.symbol) ? "star.fill" : "star")
                }.buttonStyle(EvaButtonStyle(variant: .secondary))
                Text(info.source).font(.caption).foregroundStyle(Palette.muted)
                GroupBox(info.name) {
                    LabeledContent(info.priceDivisor == 100 ? "Precio cada 100 VN" : "Último precio", value: currencyText(detail.quote.price, info.currency))
                    LabeledContent("Mercado", value: info.market)
                    LabeledContent(info.type + " · " + info.currency, value: "Lote mínimo \(info.lotSize)")
                    Text("Volumen: \(detail.quote.volume.formatted())").font(.caption)
                    if !info.relatedSymbols.isEmpty { Text(info.relatedSymbols.joined(separator: ", ")) }
                }
                GroupBox("Caja de puntas") {
                    Grid(alignment: .leading) {
                        GridRow { Text("Cantidad"); Text("Compra"); Text("Venta"); Text("Cantidad") }
                        ForEach(Array(zip(detail.quote.bids, detail.quote.asks).enumerated()), id: \.offset) { _, levels in
                            GridRow {
                                Text(levels.0.size.formatted())
                                Text(currencyText(levels.0.price, info.currency))
                                Text(currencyText(levels.1.price, info.currency))
                                Text(levels.1.size.formatted())
                            }
                        }
                    }.font(.caption.monospacedDigit())
                }
                DisclosureGroup("Historial diario · \(detail.bars.count) ruedas") {
                    ForEach(detail.bars.reversed()) { bar in
                        VStack(alignment: .leading) {
                            Text(bar.date).fontWeight(.medium)
                            Text("Apertura \(numberText(bar.open)) · Máx. \(numberText(bar.high)) · Mín. \(numberText(bar.low))")
                            Text("Cierre \(numberText(bar.close)) · Vol. \(bar.volume.formatted())")
                        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                GroupBox("Próximos dividendos") {
                    if detail.events.isEmpty { Text("Sin fechas anunciadas") }
                    ForEach(detail.events) { event in
                        LabeledContent("Ex-dividendo", value: event.exDate)
                        LabeledContent("Pago", value: event.paymentDate)
                        LabeledContent("Por acción", value: currencyText(event.amount, event.currency))
                    }
                }
                GroupBox("Operar") {
                    if info.priceDivisor == 100 { Text("Cantidad en VN · costo = precio × VN / 100").font(.caption) }
                    Picker("Operación", selection: $side) {
                        ForEach(OrderSide.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                    LabeledContent("Nominales") {
                        TextField("Cantidad", text: $quantity).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    TextField("Precio límite en ARS (opcional)", text: $limit).keyboardType(.decimalPad)
                    Button("Validar \(side.label.lowercased())") {
                        Task { await model.validate(side: side, quantity: quantity, limit: limit) }
                    }.buttonStyle(EvaButtonStyle())
                }.disabled(model.busy)
                if let receipt = model.receipt { Text("Orden \(receipt.orderId) · \(receipt.status)") }
            } else if model.error == nil {
                ProgressView("Cargando activo…")
            }
            if let error = model.error {
                Text(error)
                Button("Reintentar") {
                    Task {
                        if model.detail == nil { await model.load() }
                        else { await model.validate(side: side, quantity: quantity, limit: limit) }
                    }
                }
            }
        }
        .task { await model.load() }
        .sheet(item: $model.reviewed) { order in
            OrderReview(order: order) { receipt in
                model.receipt = receipt
                model.reviewed = nil
            }
        }
    }
}

struct OrderReview: View {
    @EnvironmentObject private var account: AccountViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var sending = false
    @State private var error: String?
    let order: ReviewedOrder
    let completed: (OrderReceipt) -> Void

    var body: some View {
        let estimate = order.estimate
        NavigationStack {
            Form {
                LabeledContent(estimate.side.label, value: "\(estimate.quantity) × \(estimate.symbol)")
                LabeledContent("Precio", value: currencyText(estimate.price, estimate.currency))
                LabeledContent("Comisión", value: currencyText(estimate.commission, estimate.currency))
                LabeledContent("Impuestos", value: currencyText(estimate.tax, estimate.currency))
                LabeledContent(estimate.side == .buy ? "Total a debitar" : "Total a acreditar",
                               value: currencyText(estimate.total, estimate.currency))
                LabeledContent("Estado previsto", value: estimate.expectedStatus.capitalized)
                if let error { Text(error) }
                Button(account.mode == .unconfigured ? "Confirmación no disponible" : error == nil ? "Confirmar \(estimate.side.label.lowercased())" : "Reintentar confirmación") {
                    guard !sending else { return }
                    sending = true
                    Task {
                        defer { sending = false }
                        do { completed(try await account.place(order)) }
                        catch { self.error = error.localizedDescription }
                    }
                }.disabled(sending || account.mode == .unconfigured)
                Button("Volver", role: .cancel) { dismiss() }.disabled(sending)
            }
            .navigationTitle("Confirmar orden")
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(sending)
        .presentationDetents([.medium, .large])
    }
}

struct AssetPicker: View {
    @EnvironmentObject private var account: AccountViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    var selectedSymbols: Set<String> = []
    let select: (CatalogInstrument) -> Void

    private var instruments: [CatalogInstrument] {
        account.catalog.filter {
            $0.tradable && (search.isEmpty || $0.symbol.localizedStandardContains(search) || $0.name.localizedStandardContains(search))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if account.catalog.isEmpty {
                    Text("Cargá el catálogo para elegir un activo.")
                    Button("Reintentar") { Task { await account.refresh() } }
                }
                groups(instruments.filter { account.favoriteSymbols.contains($0.symbol) }, title: "Tus favoritos")
                groups(instruments, title: "Todo el catálogo")
            }
            .searchable(text: $search, prompt: "Buscar por nombre o símbolo")
            .navigationTitle("Elegí un activo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private func groups(_ instruments: [CatalogInstrument], title: String) -> some View {
        ForEach(["CEDEAR", "ACCION", "BONO"], id: \.self) { category in
            let items = instruments.filter { $0.category == category }
            if !items.isEmpty {
                SwiftUI.Section(title + " · " + categoryTitle(category)) {
                    ForEach(items) { item in
                        Button {
                            select(item)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.symbol + " · " + item.name).font(.subheadline.weight(.medium))
                                    if let price = item.price {
                                        Text(currencyText(price, item.currency)).font(.caption)
                                    } else { Text("Sin cotización").font(.caption) }
                                    Text(item.source).font(.caption2).foregroundStyle(Palette.muted)
                                }
                                Spacer()
                                Image(systemName: selectedSymbols.contains(item.symbol) ? "checkmark" : "plus.circle")
                            }
                        }.disabled(selectedSymbols.contains(item.symbol))
                    }
                }
            }
        }
    }
}
