import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var currency: Currency
    @Binding var hidden: Bool
    let showDetail: (Detail) -> Void
    let openWallet: (Currency) -> Void
    let openSearch: () -> Void
    let openCopilot: () -> Void

    var body: some View {
        ContentColumn {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    EvaEyebrow("Resumen de cuenta")
                    Text("Vista general").font(.system(.title, weight: .bold)).tracking(-0.8)
                }
                Spacer()
                BalanceVisibility(hidden: $hidden)
            }
            BackendStatus()
            let data = account.overview
            EvaCard(title: "Patrimonio total", subtitle: "Balance", icon: "chart.pie") {
                HStack(alignment: .center) {
                    EvaEyebrow("Expresado en " + currency.rawValue)
                    Spacer(minLength: 4)
                    Menu {
                        ForEach(Currency.allCases) { option in Button(option.rawValue) { currency = option } }
                    } label: {
                        HStack(spacing: 5) { Text(currency.code); Image(systemName: "chevron.down") }
                            .font(.system(.caption, design: .monospaced, weight: .semibold))
                            .padding(10).frame(minHeight: 44)
                            .background(Palette.lavender, in: RoundedRectangle(cornerRadius: 9))
                    }.accessibilityLabel("Moneda del patrimonio").accessibilityIdentifier("home.currency")
                }
                LargeAmount(value: currency == .pesos ? data?.equityNowArs : data?.equityUsd,
                            currency: currency.code, hidden: hidden)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Divider().overlay(Palette.line)
                HStack {
                    Text("Resultado del día").font(.subheadline).foregroundStyle(Palette.muted)
                    Spacer()
                    Text(balanceText(gain, currency: currency.code, hidden: hidden))
                        .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .foregroundStyle(gain.map { $0 < 0 ? Palette.danger : Palette.positive } ?? Palette.muted)
                }
                if let percent = data?.pnlPct {
                    EvaBadge(text: numberText(percent) + "% en el día", tone: percent < 0 ? .danger : .positive,
                             icon: percent < 0 ? "arrow.down.right" : "arrow.up.right")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                EvaStatTile(title: "Disponible inmediato", code: "ARS / T0", icon: "arrow.down.left",
                            value: balanceText(data?.cash.t0, currency: "ARS", hidden: hidden)) { openWallet(.pesos) }
                EvaStatTile(title: "Saldo en dólares", code: "USD", icon: "dollarsign",
                            value: balanceText(data?.cash.usd, currency: "USD", hidden: hidden)) { openWallet(.dollars) }
                EvaStatTile(title: "Próxima liquidación", code: "ARS / T1", icon: "clock",
                            value: balanceText(data?.cash.t1, currency: "ARS", hidden: hidden)) { openWallet(.pesos) }
                EvaStatTile(title: "Activos en cartera", code: "TENENCIAS", icon: "square.stack.3d.up",
                            value: hidden && data != nil ? "••••" : data.map { String($0.positions.count) } ?? "—") { showDetail(.evolution) }
            }
            EvolutionCard(points: [], hidden: hidden, currency: currency, exchangeRate: data?.usdValuedAtMep)
            Button(action: openSearch) { SearchBox { Text("Buscar una inversión") } }
                .buttonStyle(.plain).accessibilityLabel("Buscar inversiones")
            if let opportunity = data?.fx?.bestRulo, opportunity.profitable, let net = opportunity.netPct {
                Button { showDetail(.radar) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        EvaBadge(text: "Radar de dólar", tone: .positive, icon: "scope")
                        Text("Rulo estimado +\(numberText(net))% neto").font(.headline)
                        Label("Ver oportunidad", systemImage: "arrow.up.right").font(.subheadline)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
                        .panel(fill: Palette.positiveSurface, shadow: false)
                }.buttonStyle(.plain)
            }
            MoneyActions(actions: [.deposit, .withdraw, .activity], showDetail: showDetail)
            Button(action: openCopilot) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").font(.title3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Tu próxima decisión").font(.headline)
                        Text("Prepará y revisá una operación con el Copiloto.").font(.caption)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                }
            }.buttonStyle(EvaButtonStyle(expand: true))
            if let updated = data?.updatedAt { EvaEyebrow("Actualizado · " + updated) }
        }
        .accessibilityIdentifier("screen.home")
        .refreshable { await account.refresh() }
    }

    private var gain: Double? {
        guard let data = account.overview, let gain = data.pnlArs else { return nil }
        if currency == .pesos { return gain }
        guard let mep = data.usdValuedAtMep, mep > 0 else { return nil }
        return gain / mep
    }
}

private struct EvaStatTile: View {
    let title, code, icon, value: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    EvaEyebrow(code)
                    Spacer(minLength: 0)
                    Image(systemName: icon).font(.caption).foregroundStyle(Palette.accent)
                }
                Text(value).font(.system(.title3, design: .monospaced, weight: .bold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(title).font(.caption).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 103, alignment: .leading)
            .padding(14).panel(shadow: false)
        }.buttonStyle(.plain)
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
            VStack(alignment: .leading, spacing: 5) {
                EvaEyebrow("Saldos y liquidación")
                Text("Tu dinero").font(.system(.title, weight: .bold)).tracking(-0.8)
            }
            BackendStatus()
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
                    .accessibilityIdentifier("wallet.currency.\(option.code)")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(currency == .pesos ? "Tu disponible informado" : "Tu saldo en dólares").font(.body)
                        Spacer()
                        BalanceVisibility(hidden: $hidden)
                    }
                    EvaEyebrow(currency == .pesos ? "ARS / DISPONIBLE" : "USD / SALDO")
                    Text(availableText).font(.system(.largeTitle, design: .monospaced, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.65)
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
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expandido" : "Contraído")
                .accessibilityIdentifier("wallet.terms")
                if expanded {
                    BalanceTerms(cash: account.overview?.cash, currency: currency, hidden: hidden)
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
                Text("—")
                if currency == .pesos {
                    LabeledContent("En cauciones", value: "—")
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
        let cash = account.overview?.cash
        return balanceText(currency == .pesos ? cash?.totalArs : cash?.usd, currency: currency.code, hidden: hidden)
    }
}

struct BalanceTerms: View {
    let cash: SimulatorOverview.Cash?
    let currency: Currency
    let hidden: Bool

    var body: some View {
        ForEach(["T0", "T1", "T2", "T3"], id: \.self) { term in
            LabeledContent(term, value: balanceText(currency == .pesos ? (term == "T0" ? cash?.t0 : term == "T1" ? cash?.t1 : nil) : nil, currency: currency.code, hidden: hidden))
                .accessibilityIdentifier("wallet.term.\(term)")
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
                        .font(.caption).foregroundStyle(Palette.muted)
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
                    .font(.caption).foregroundStyle(Palette.muted)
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
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.strongLine.opacity(0.7), lineWidth: 1) }
    }
}

struct BalanceVisibility: View {
    @Binding var hidden: Bool

    var body: some View {
        Button { hidden.toggle() } label: {
            Image(systemName: hidden ? "eye.slash" : "eye")
                .font(.system(size: 20))
                .foregroundStyle(Palette.accent)
                .frame(minWidth: 44, minHeight: 44)
                .background(Palette.lavender, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hidden ? "Mostrar saldos" : "Ocultar saldos")
        .accessibilityIdentifier("balance.visibility")
    }
}

struct MoneyActions: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let actions: [Detail]
    let showDetail: (Detail) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 2 : actions.count), spacing: 10) {
            ForEach(actions) { action in
                Button { showDetail(action) } label: {
                    VStack(spacing: 8) {
                        Image(systemName: action.icon).font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Palette.accent).frame(height: 27)
                        Text(action.rawValue).font(.caption)
                            .multilineTextAlignment(.center).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 70).padding(8)
                    .panel(fill: Palette.mist, shadow: false)
                }.buttonStyle(.plain).accessibilityLabel(action.rawValue)
            }
        }
    }
}

struct LargeAmount: View {
    let value: Double?
    let currency: String
    let hidden: Bool
    var body: some View {
        Text(value.map { hidden ? "••••" : currencyText($0, currency) } ?? "—")
            .font(.system(.title, design: .monospaced, weight: .bold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55).allowsTightening(true)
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
        EvaCard(title: "Evolución de la cuenta", subtitle: "Histórico", icon: "chart.xyaxis.line") {
            if let first = values.first, let last = values.last, first > 0 {
                EvaBadge(text: hidden ? "••••" : numberText((last / first - 1) * 100) + "%", tone: last >= first ? .positive : .danger)
            }
            ZStack {
                EvaGrid()
                if values.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.xyaxis.line").font(.title3).foregroundStyle(Palette.accent.opacity(0.6))
                        Text("Sin datos históricos disponibles").font(.caption).foregroundStyle(Palette.muted)
                    }.padding(12).background(Palette.paper.opacity(0.92), in: RoundedRectangle(cornerRadius: 9))
                } else if !hidden {
                    Canvas { context, size in
                        let low = values.min() ?? 0
                        let range = max(1, (values.max() ?? 1) - low)
                        var path = Path()
                        for (index, value) in values.enumerated() {
                            let point = CGPoint(x: size.width * Double(index) / Double(max(1, values.count - 1)),
                                                y: size.height * (1 - (value - low) / range))
                            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                        }
                        context.stroke(path, with: .color(Palette.accent), lineWidth: 2)
                    }
                } else { Text("••••").font(.title) }
            }.frame(height: 115)
        }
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
