import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @Binding var currency: Currency
    @Binding var hidden: Bool
    let showDetail: (Detail) -> Void
    let openWallet: (Currency) -> Void
    let openSearch: () -> Void

    var body: some View {
        ContentColumn {
            Button(action: openSearch) { SearchBox { Text("Buscar por nombre o símbolo") } }
                .buttonStyle(.plain)
                .accessibilityLabel("Buscar inversiones")

            let data = account.snapshot
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(currency.code).font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white).frame(width: 25, height: 25)
                        .background(Palette.violet, in: Circle())
                    Text("Total").font(.headline)
                    Spacer()
                    Menu {
                        ForEach(Currency.allCases) { option in
                            Button(option.rawValue) { currency = option }
                        }
                    } label: {
                        Text("Expresado en") + Text(" \(currency.rawValue) ⌄").foregroundColor(Palette.accent)
                    }.font(.caption)
                }
                HStack {
                    LargeAmount(value: currency == .pesos ? data?.portfolio.totalArs : data?.portfolio.totalUsd,
                                currency: currency.code, hidden: hidden)
                    Spacer()
                    BalanceVisibility(hidden: $hidden)
                }
                Text("Rend. acumulado = " + balanceText(gain, currency: currency.code, hidden: hidden))
                    .font(.caption).foregroundStyle(Palette.muted)
            }.padding(14).panel(radius: 8)

            EvolutionCard(points: data?.evolution ?? [], hidden: hidden, currency: currency,
                          exchangeRate: data?.portfolio.exchangeRate)

            VStack(alignment: .leading, spacing: 10) {
                Text("Disponible para invertir").font(.subheadline).foregroundStyle(Palette.muted)
                ForEach(Currency.allCases) { option in
                    Button { openWallet(option) } label: {
                        HStack {
                            Text(option.rawValue)
                            Spacer()
                            Text(balanceText(data?.balance.available[option.code]?["T0"], currency: option.code, hidden: hidden))
                                .monospacedDigit()
                            Image(systemName: "chevron.right").foregroundStyle(Palette.accent)
                        }.frame(minHeight: 38)
                    }.buttonStyle(.plain)
                    if option == .pesos { Divider() }
                }
            }.padding(14).panel(radius: 8)

            MoneyActions(actions: [.deposit, .withdraw, .activity], showDetail: showDetail)

            Button { showDetail(.webinar) } label: {
                Text("Contenido destacado")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .panel(fill: Palette.ink, radius: 8, shadow: false)
            }
            .buttonStyle(.plain)
        }
        .refreshable { await account.refresh() }
    }

    private var gain: Double? {
        guard let data = account.snapshot, data.portfolio.exchangeRate > 0 else { return nil }
        return data.portfolio.positions.reduce(0) {
            $0 + $1.gain * ($1.currency == "USD" ? data.portfolio.exchangeRate : 1)
        } / (currency == .pesos ? 1 : data.portfolio.exchangeRate)
    }
}

struct WalletScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @Binding var currency: Currency
    @Binding var hidden: Bool
    @Binding var expanded: Bool
    let showDetail: (Detail) -> Void
    let openFunds: () -> Void

    var body: some View {
        ContentColumn {
            HStack(spacing: 0) {
                ForEach(Currency.allCases) { option in
                    Button { currency = option } label: {
                        Text(option.rawValue)
                            .font(.body.weight(.medium))
                            .foregroundStyle(currency == option ? Palette.accent : Palette.muted)
                            .frame(maxWidth: .infinity, minHeight: 53)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(currency == option ? Palette.accent : Palette.muted)
                                    .frame(height: currency == option ? 2 : 1)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(currency == option ? .isSelected : [])
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Tu disponible total").font(.body)
                        Spacer()
                        BalanceVisibility(hidden: $hidden)
                    }
                    Text(availableText).font(.title.monospacedDigit())
                }
                Divider()
                Button {
                    expanded.toggle()
                } label: {
                    HStack {
                        Text("Plazos de tu dinero")
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expandido" : "Contraído")
                if expanded {
                    BalanceTerms(balance: account.snapshot?.balance, currency: currency, hidden: hidden)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .panel()

            MoneyActions(actions: [.deposit, .withdraw, .activity, .accounts], showDetail: showDetail)

            VStack(alignment: .leading, spacing: 9) {
                Text("Dinero comprometido").font(.headline)
                    .padding(.bottom, 7)
                Text("Por operaciones pendientes").font(.subheadline)
                Text(balanceText(account.snapshot?.balance.reserved[currency.code], currency: currency.code, hidden: hidden))
                if currency == .pesos {
                    LabeledContent("En cauciones", value: balanceText(account.snapshot?.balance.caucionArs, currency: "ARS", hidden: hidden))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .panel()

            Button(action: openFunds) {
                HStack(spacing: 10) {
                    Image(currency == .pesos ? "PesoCoin" : "DollarCoin")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                        .clipShape(Circle())
                        .accessibilityHidden(true)
                    Text(currency == .pesos ? "Fondos comunes de inversión en pesos" : "Fondos comunes de inversión en dólares")
                        .font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    Image(systemName: "info.circle").foregroundStyle(Palette.accent)
                }
                .padding(8)
                .panel(fill: Palette.lavender, radius: 8, shadow: false)
            }
            .buttonStyle(.plain)
        }
    }

    private var availableText: String {
        guard let terms = account.snapshot?.balance.available[currency.code] else { return "—" }
        return hidden ? "••••" : currencyText(terms.values.reduce(0, +), currency.code)
    }
}

struct BalanceTerms: View {
    let balance: CashBalance?
    let currency: Currency
    let hidden: Bool

    var body: some View {
        ForEach(["T0", "T1", "T2", "T3"], id: \.self) { term in
            LabeledContent(term, value: balanceText(balance?.available[currency.code]?[term], currency: currency.code, hidden: hidden))
        }
        .font(.subheadline.monospacedDigit())
    }
}

struct HoldingsRows: View {
    let positions: [Holding]
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if positions.isEmpty { Text("Sin tenencias") }
            ForEach(positions) { holding in
                LabeledContent(holding.symbol, value: hidden ? "••••" : currencyText(holding.valuation, holding.currency))
                if !hidden {
                    Text("\(numberText(holding.quantity)) nominales · Promedio \(currencyText(holding.averagePrice, holding.currency)) · Rendimiento \(numberText(holding.returnPercent))%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct ActivityRows: View {
    let activities: [AccountActivity]
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if activities.isEmpty { Text("Sin movimientos") }
            ForEach(activities) { item in
                LabeledContent(item.kind + " · " + item.symbol, value: hidden ? "••••" : currencyText(item.amount, item.currency))
                Text([item.date, item.orderId].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct SearchBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
            Spacer(minLength: 7)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
        .foregroundStyle(Palette.muted)
        .padding(.horizontal, 13)
        .frame(minHeight: 34)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line, lineWidth: 2) }
    }
}

struct BalanceVisibility: View {
    @Binding var hidden: Bool

    var body: some View {
        Button { hidden.toggle() } label: {
            Image(systemName: hidden ? "eye.slash" : "eye")
                .font(.system(size: 20))
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 28, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hidden ? "Mostrar saldos" : "Ocultar saldos")
    }
}

struct MoneyActions: View {
    let actions: [Detail]
    let showDetail: (Detail) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: actions.count == 4 ? 8 : 22) {
            ForEach(actions) { action in
                Button { showDetail(action) } label: {
                    VStack(spacing: 10) {
                        Image(systemName: action.icon)
                            .font(.system(size: actions.count == 4 ? 21 : 25, weight: .medium))
                            .foregroundStyle(Palette.accent)
                            .frame(maxWidth: .infinity, minHeight: actions.count == 4 ? 44 : 51)
                            .panel(radius: 8)
                        Text(action.rawValue)
                            .font(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.68)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct LargeAmount: View {
    let value: Double?
    let currency: String
    let hidden: Bool
    var body: some View {
        if let value {
            if hidden { Text("••••").font(.largeTitle) }
            else {
                let parts = currencyText(value, currency).split(separator: ",")
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(parts.first.map(String.init) ?? "").font(.title.weight(.medium))
                    Text(parts.last.map(String.init) ?? "00").font(.caption).baselineOffset(11)
                }.monospacedDigit()
            }
        } else {
            Text("—").font(.title)
        }
    }
}

struct EvolutionCard: View {
    let points: [DashboardSnapshot.Valuation]
    let hidden: Bool
    let currency: Currency
    let exchangeRate: Double?
    private var values: [Double] {
        if currency == .pesos { return points.map(\.value) }
        guard let exchangeRate, exchangeRate > 0 else { return [] }
        return points.map { $0.value / exchangeRate }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Evolución anual de mi cuenta").font(.subheadline).foregroundStyle(Palette.muted)
            if let first = values.first, let last = values.last, first > 0 {
                Text(hidden ? "••••" : numberText((last / first - 1) * 100) + "%")
                    .font(.subheadline)
            } else {
                Text("—").font(.subheadline)
            }
            if values.isEmpty {
                Text("Sin datos de evolución")
                    .font(.caption).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, minHeight: 65)
            } else if !hidden {
                Text("Máx. " + currencyText(values.max() ?? 0, currency.code))
                    .frame(maxWidth: .infinity, alignment: .trailing).font(.caption2)
                Canvas { context, size in
                    let low = values.min() ?? 0
                    let range = max(1, (values.max() ?? 1) - low)
                    var path = Path()
                    for (index, value) in values.enumerated() {
                        let point = CGPoint(x: size.width * Double(index) / Double(max(1, values.count - 1)),
                                            y: size.height * (1 - (value - low) / range))
                        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(Palette.accent), lineWidth: 1.5)
                }.frame(height: 65)
                Text("Mín. " + currencyText(values.min() ?? 0, currency.code))
                    .frame(maxWidth: .infinity, alignment: .trailing).font(.caption2)
                Text("Valuación de las tenencias actuales en las ruedas disponibles.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(14).panel(radius: 8)
    }
}

func balanceText(_ value: Double?, currency: String, hidden: Bool) -> String {
    guard let value else { return "—" }
    return hidden ? "••••" : currencyText(value, currency)
}

func categoryTitle(_ category: String) -> String {
    switch category {
    case "CEDEAR": "CEDEARs"
    case "ACCION": "Acciones"
    case "BONO": "Bonos"
    case "FCI": "FCI"
    default: category
    }
}
