import SwiftUI

struct MarketMoversPanel: View {
    @EnvironmentObject private var account: AccountViewModel
    let query: String
    var hidden = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    EvaEyebrow("Cotizaciones")
                    Text(query.isEmpty ? "Qué se movió" : "Activos del mercado").font(.headline)
                }
                Spacer()
                Button("Escanear") { Task { await account.refreshMarket(force: true) } }
                    .font(.caption.weight(.semibold))
                    .disabled(account.mode != .live || account.marketLoading)
            }
            if account.marketLoading { ProgressView("Consultando precios…") }
            if let error = account.marketError { Text(error).font(.caption).foregroundStyle(Palette.muted) }
            if let data = account.market {
                if let updated = data.updatedAt {
                    Text("Actualizado \(updated)" + (data.scanning ? " · actualizando…" : ""))
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                if let event = data.event { Text(event.headline).font(.caption) }
                if query.isEmpty {
                    if !data.losers.isEmpty {
                        Text("Bajaron más").font(.subheadline.weight(.semibold))
                        MarketAssetList(rows: Array(data.losers.prefix(3)), hidden: hidden)
                    }
                    if !data.gainers.isEmpty {
                        Text("Subieron más").font(.subheadline.weight(.semibold))
                        MarketAssetList(rows: Array(data.gainers.prefix(3)), hidden: hidden)
                    }
                    DisclosureGroup("Todo el mercado") { MarketAssetList(rows: data.rows, hidden: hidden) }
                } else {
                    let matches = data.rows.filter {
                        $0.symbol.localizedStandardContains(query) || $0.kind.localizedStandardContains(query)
                    }
                    if matches.isEmpty { Text("Sin activos para esta búsqueda").font(.subheadline) }
                    MarketAssetList(rows: matches, hidden: hidden)
                }
                if data.rows.isEmpty { Text("Sin cotizaciones disponibles").font(.subheadline) }
                ForEach(Array(data.notes.enumerated()), id: \.offset) { _, note in
                    Text(InvestorCopy.message(note)).font(.caption2).foregroundStyle(Palette.muted)
                }
            } else if !account.marketLoading && account.marketError == nil {
                Text("Sin cotizaciones disponibles").font(.subheadline).foregroundStyle(Palette.muted)
            }
        }.padding(14).panel(shadow: false)
    }
}

struct MarketAssetList: View {
    @State private var selected: MarketSnapshot.Row?
    let rows: [MarketSnapshot.Row]
    let hidden: Bool

    var body: some View {
        VStack(spacing: 12) {
            ForEach(rows) { row in
                Button { selected = row } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.symbol).font(.system(.subheadline, design: .monospaced, weight: .bold))
                            Text(row.kind).font(.caption)
                            if !row.live { Text("Cotización anterior").font(.caption2) }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(hidden ? "••••" : row.last.map(numberText) ?? "—")
                                .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                            if let change = row.dayChangePct {
                                EvaBadge(text: numberText(change) + "%", tone: change < 0 ? .danger : .positive,
                                         icon: change < 0 ? "arrow.down.right" : "arrow.up.right")
                            } else { Text("—").font(.caption) }
                        }.monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption)
                    }.foregroundStyle(row.live ? Palette.ink : Palette.muted)
                        .frame(minHeight: 55).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .sheet(item: $selected) { row in
            MarketAssetScreen(row: row, hidden: hidden)
        }
    }
}

private struct MarketAssetScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    let row: MarketSnapshot.Row
    let hidden: Bool

    var body: some View {
        SheetScaffold(title: row.symbol) {
            BackendStatus()
            LabeledContent("Precio informado", value: hidden ? "••••" : row.last.map(numberText) ?? "—")
            LabeledContent("Variación del día", value: row.dayChangePct.map { numberText($0) + "%" } ?? "—")
            LabeledContent("Desde la noticia", value: row.sinceEventPct.map { numberText($0) + "%" } ?? "—")
            Text(row.updated).font(.caption).foregroundStyle(Palette.muted)
            if !row.live { Text("Esta cotización no es de hoy.").font(.caption) }
            Button { account.toggleFavorite(row.symbol) } label: {
                Label(account.favoriteSymbols.contains(row.symbol) ? "Quitar de favoritos" : "Guardar en favoritos",
                      systemImage: account.favoriteSymbols.contains(row.symbol) ? "star.fill" : "star")
            }.buttonStyle(EvaButtonStyle(variant: .secondary))
            ManualOrderForm(hidden: hidden, initialSymbol: row.symbol)
        }
    }
}

@MainActor
private final class RadarViewModel: ObservableObject {
    @Published private(set) var data: RadarSnapshot?
    @Published private(set) var error: String?
    @Published private(set) var loading = false

    func load(using service: any IOLBackendServiceProtocol, force: Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let data = try await service.radar(force: force)
            try Task.checkCancellation()
            self.data = data
            error = nil
        } catch {
            if !Task.isCancelled { data = nil; self.error = error.localizedDescription }
        }
    }
}

struct RadarScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hideBalances") private var hidden = false
    @StateObject private var radar = RadarViewModel()
    @StateObject private var order = ManualOrderViewModel()
    @State private var mode = FXMode.buyUsd
    @State private var amount = ""
    @State private var sellAll = false

    private var input: FXOrderInput? {
        if mode == .sellUsd && sellAll { return FXOrderInput(mode: mode, amountArs: nil, amountUsd: nil) }
        guard let amount = decimalInput(amount), amount > 0 else { return nil }
        return FXOrderInput(mode: mode, amountArs: mode == .sellUsd ? nil : amount,
                            amountUsd: mode == .sellUsd ? amount : nil)
    }

    var body: some View {
        SheetScaffold(title: "Radar de dólar") {
            BackendStatus()
            HStack {
                LabeledContent("MEP de referencia", value: balanceText(radar.data?.mepRef, currency: "ARS", hidden: hidden))
                Button("Escanear") { Task { await radar.load(using: account.service, force: true) } }
                    .disabled(radar.loading || order.reviewing || order.executing || account.mode != .live)
                    .accessibilityIdentifier("radar.scan")
            }.font(.subheadline)
            if radar.loading { ProgressView("Consultando Radar…") }
            if let error = radar.error { Text(error).font(.subheadline) }
            if let data = radar.data {
                if let updated = data.updatedAt {
                    Text("Actualizado \(updated)" + (data.scanning ? " · actualizando…" : ""))
                        .font(.caption).foregroundStyle(Palette.muted)
                }
                if let best = data.opportunities.first {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(best.profitable ? "Rulo disponible" : "Sin rulo rentable ahora").font(.headline)
                        Text("Comprar vía \(best.buyVia) · vender vía \(best.sellVia)").font(.subheadline)
                        if let net = best.netPct { Text("Neto estimado: \(numberText(net))%").font(.subheadline) }
                        if let depth = best.maxUsd {
                            LabeledContent("Puntas disponibles", value: balanceText(depth, currency: "USD", hidden: hidden))
                        }
                        if best.profitable { Button("Preparar rulo") { mode = .rulo; amount = "" } }
                    }.padding(14).panel(fill: Palette.mist, shadow: false)
                }
                operationForm
                if data.rows.isEmpty { Text("Sin puertas disponibles").foregroundStyle(Palette.muted) }
                ForEach(data.rows) { row in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(row.id).font(.headline)
                        Text(row.arsSymbol + " / " + row.usdSymbol).font(.caption)
                        if row.id == data.cheapestBuy?.id { Text("La más barata para comprar").font(.caption).foregroundStyle(Palette.positive) }
                        if row.id == data.bestSell?.id { Text("La que más paga al vender").font(.caption).foregroundStyle(Palette.positive) }
                        if row.status == "ok" {
                            LabeledContent("Te cuesta el dólar", value: balanceText(row.buyUsd, currency: "ARS", hidden: hidden))
                            LabeledContent("Te pagan el dólar", value: balanceText(row.sellUsd, currency: "ARS", hidden: hidden))
                            LabeledContent("vs MEP", value: row.vsMepPct.map { numberText($0) + "%" } ?? "—")
                            LabeledContent("Hay para", value: balanceText(row.depthBuyUsd, currency: "USD", hidden: hidden))
                        } else {
                            Text(InvestorCopy.message(row.reason)).font(.caption).foregroundStyle(Palette.muted)
                        }
                    }.font(.subheadline).padding(14).panel(shadow: false)
                }
                ForEach(Array(data.notes.enumerated()), id: \.offset) { _, note in
                    Text(InvestorCopy.message(note)).font(.caption).foregroundStyle(Palette.muted)
                }
            }
        }
        .sheet(item: $order.reviewed) { reviewed in
            OperationProposalScreen(model: order, reviewed: reviewed, hidden: hidden) {
                guard let input else { return }
                await order.reviewFX(input, using: account.service)
            }.id(reviewed.id)
        }
        .task(id: account.mode) {
            guard account.mode == .live else { return }
            repeat {
                if scenePhase == .active && !order.reviewing && !order.executing && order.reviewed == nil {
                    await radar.load(using: account.service)
                }
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            } while !Task.isCancelled
        }
    }

    private var operationForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Operación de dólar", selection: $mode) {
                ForEach(FXMode.allCases) { item in Text(item.title).tag(item) }
            }.pickerStyle(.segmented)
            if mode == .sellUsd { Toggle("Vender todo el saldo en dólares", isOn: $sellAll).font(.subheadline) }
            if mode != .sellUsd || !sellAll {
                TextField(mode == .sellUsd ? "Monto en USD" : "Monto en ARS", text: $amount, prompt: Text(mode == .sellUsd ? "Monto en USD" : "Monto en ARS").foregroundStyle(Palette.muted))
                    .keyboardType(.decimalPad).textFieldStyle(EvaTextFieldStyle())
            }
            if let error = order.error { Text(error).font(.subheadline) }
            if let result = order.result { ExecutionSummary(run: result, hidden: hidden) }
            Button(order.reviewing ? "Revisando…" : "Revisar propuesta") {
                guard let input else { return }
                Task { await order.reviewFX(input, using: account.service) }
            }
            .buttonStyle(EvaButtonStyle(expand: true))
            .disabled(input == nil || account.mode != .live || order.reviewing || order.executing || radar.loading)
        }
        .disabled(order.reviewing || order.executing)
        .onChange(of: mode) { _, _ in amount = ""; sellAll = false }
        .padding(14).panel()
    }
}
