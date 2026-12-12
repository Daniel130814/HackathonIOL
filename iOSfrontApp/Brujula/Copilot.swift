import SwiftUI

struct CopilotScreen: View {
    private static let ar = Locale(identifier: "es_AR")

    @Environment(\.dismiss) private var dismiss
    @State private var mode = CopilotMode.monthly
    @State private var monthlyAmount = ""
    @State private var liquidityAmount = ""
    @State private var choosingAction = false
    @State private var choosingPurchase = false
    @State private var selectedPack: InvestmentPack?
    @State private var destination = ""
    @State private var declaration: Declaration?
    @State private var acceptingDeclaration = false
    @State private var symbol = ""
    @State private var quantity = ""
    @State private var limit = ""
    @EnvironmentObject private var account: AccountViewModel
    @StateObject private var model = CopilotViewModel()
    @State private var reviewed: ReviewedOrder?
    @State private var receipt: OrderReceipt?
    @State private var calculation: Task<Void, Never>?
    @State private var validationTask: Task<Void, Never>?
    @State private var hidden: Bool
    @State private var acknowledged = false
    @State private var approved = false

    init(hideAmounts: Bool) {
        _hidden = State(initialValue: hideAmounts)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Heading("IOL Copiloto")
                Spacer()
                Button("Listo") { dismiss() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .background(Palette.violet.ignoresSafeArea(edges: .top))
            ScrollViewReader { scroll in
                ContentColumn {
                    if let result = model.result {
                        review(result)
                    } else {
                        configuration
                    }
                }
                .onChange(of: model.result != nil) { _, _ in
                    scroll.scrollTo("copilot.top")
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.accent)
        .background(Palette.canvas.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .sheet(item: $reviewed) { order in
            OrderReview(order: order) { result in
                receipt = result
                reviewed = nil
            }
        }
        .sheet(isPresented: $choosingAction) {
            AssetPicker(selectedSymbols: Set(model.allocations.map(\.symbol))) { item in
                model.addAllocation(item.symbol)
                model.failure = nil
            }
        }
        .sheet(isPresented: $choosingPurchase) {
            AssetPicker { item in symbol = item.symbol }
        }
        .sheet(item: $declaration) { item in
            SheetScaffold(title: "Declaración jurada · " + item.symbol) {
                Text(item.text)
                Button("Aceptar declaración jurada") {
                    acceptingDeclaration = true
                    Task {
                        defer { acceptingDeclaration = false }
                        do {
                            try await account.service.acceptDeclaration(item.symbol)
                            declaration = nil
                            await account.refresh()
                            if let input = model.lastRequest { await model.estimate(input, using: account.service) }
                        } catch { model.failure = error.localizedDescription; declaration = nil }
                    }
                }.buttonStyle(.borderedProminent).disabled(acceptingDeclaration || account.mode == .unconfigured)
            }.interactiveDismissDisabled(acceptingDeclaration)
        }
        .onDisappear {
            calculation?.cancel()
            validationTask?.cancel()
        }
    }

    private var configuration: some View {
        Group {
            VStack(alignment: .leading, spacing: 8) {
                Label(account.mode == .unconfigured ? "Sin datos disponibles" : "Planificá tus inversiones", systemImage: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                Text("Elegí qué querés revisar.")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .panel(fill: Palette.mist, shadow: false)
            .id("copilot.top")

            VStack(alignment: .leading, spacing: 13) {
                Picker("Qué querés hacer", selection: $mode) {
                    ForEach(CopilotMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .monthly:
                    field("Aporte del mes (ARS)", text: $monthlyAmount)
                    if !account.packs.isEmpty { packs }
                    monthlyAllocations
                case .purchase:
                    Button { choosingPurchase = true } label: {
                        HStack {
                            Text(symbol.isEmpty ? "Elegí un activo" : symbol)
                            Spacer()
                            Image(systemName: "chevron.down")
                        }
                    }
                    .disabled(account.catalog.isEmpty)
                    if let selected = account.catalog.first(where: { $0.symbol == symbol }) {
                        Text(selected.source).font(.caption).foregroundStyle(.secondary)
                        if selected.category == "BONO" {
                            Text("Cantidad en VN · precio cada 100 VN").font(.caption)
                        }
                    }
                    field("Cantidad", text: $quantity, keyboard: .numberPad)
                    field("Precio límite (ARS, opcional)", text: $limit)
                    Text("Si lo dejás vacío, se usa la cotización disponible.")
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                case .liquidity:
                    field("Efectivo a poner a rendir (ARS)", text: $liquidityAmount)
                    Text("Disponible T0 · " + (account.snapshot?.balance.available["ARS"]?["T0"].map(money) ?? "—"))
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                    if !account.caucionRates.isEmpty || !account.funds.isEmpty {
                        liquidityDestinations
                    } else {
                        Text("Sin opciones disponibles").font(.caption).foregroundStyle(Palette.muted)
                    }
                }
            }
            .disabled(model.isLoading)
            .padding(16)
            .panel()
            .onChange(of: mode) { _, _ in model.failure = nil }

            if let failure = model.failure {
                Label(failure, systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel(fill: Palette.mist, shadow: false)
            }

            primaryButton(model.isLoading ? "Calculando…" : model.failure == nil ? "Calcular simulación" : "Reintentar", enabled: account.mode != .unconfigured && !model.isLoading, action: estimate)
        }
    }

    private var liquidityDestinations: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { destination = "CAUCION" } label: {
                HStack {
                    Image(systemName: destination == "CAUCION" ? "checkmark.circle.fill" : "circle")
                    VStack(alignment: .leading) {
                        Text("Caución colocadora").font(.subheadline.weight(.medium))
                        if let rate = account.caucionRates.first {
                            Text("TNA \(percent(rate.rate)) · \(rate.days) días · Vence \(rate.dueDate)").font(.caption)
                            Text("Mínimo " + money(rate.minAmount)).font(.caption)
                            Text(rate.source).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }.buttonStyle(.plain)
            ForEach(["liquidez", "renta_fija", "variable", "usd"], id: \.self) { group in
                DisclosureGroup(fundGroupTitle(group)) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(account.funds.filter { $0.grupoPlataQuieta == group }) { fund in
                            Button { destination = fund.symbol } label: {
                                HStack(alignment: .top) {
                                    Image(systemName: destination == fund.symbol ? "checkmark.circle.fill" : "circle")
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(fund.name + " · " + fund.symbol).font(.subheadline)
                                        Text(fund.rateText).font(.caption)
                                        if fund.tnaImplicitaPct != nil && group != "variable" {
                                            Text("Estimada con la cuotaparte del " + fund.tnaVentana + ". No es una tasa garantizada.")
                                                .font(.caption2).foregroundStyle(.secondary)
                                        }
                                        if let notice = fund.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(fund.currency != "ARS")
                            Divider()
                        }
                    }.padding(.top, 8)
                }
            }
            Text("Destino elegido · " + (account.funds.first { $0.symbol == destination }?.name ?? (destination == "CAUCION" ? "Caución" : "Elegí un destino")))
                .font(.caption.weight(.medium))
        }
    }

    private func fundGroupTitle(_ group: String) -> String {
        switch group {
        case "liquidez": "Liquidez en pesos"
        case "renta_fija": "Renta fija en pesos"
        case "variable": "Renta variable y mixta"
        default: "En dólares"
        }
    }

    private var packs: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Empezá con un pack").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(account.packs) { pack in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(pack.name).font(.subheadline.weight(.semibold))
                            Text(pack.targets.map { "\($0.symbol) \($0.percent)%" }.joined(separator: " · "))
                                .font(.caption).fixedSize(horizontal: false, vertical: true)
                            Text("Variación del último mes \(numberText(pack.monthChangePercent))%").font(.caption)
                            Text(pack.window).font(.caption2).foregroundStyle(.secondary)
                            Text(pack.legend).font(.caption2).foregroundStyle(.secondary)
                            Button("Usar este pack") { model.usePack(pack); selectedPack = pack }
                                .buttonStyle(.bordered)
                        }
                        .frame(width: 235, alignment: .leading).padding(12)
                        .background(Palette.mist, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            if let selectedPack {
                DisclosureGroup("Detalle · " + selectedPack.name) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(selectedPack.targets) { row in
                            LabeledContent(row.symbol, value: "\(row.percent)%")
                        }
                        Text(selectedPack.source).font(.caption)
                        Text(selectedPack.legend).font(.caption)
                    }
                }
            }
        }
    }

    private var monthlyAllocations: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(model.allocations) { allocation in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(allocation.symbol).font(.headline)
                            Text(account.quotes.first { $0.symbol == allocation.symbol }?.name ?? "")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("Porcentaje", value: Binding(
                            get: { allocation.percent },
                            set: { model.setPercent($0, for: allocation.symbol) }
                        ), format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 45)
                        .disabled(allocation.locked || model.allocations.count == 1)
                        Text("%")
                        Button { model.toggleLock(allocation.symbol) } label: {
                            Image(systemName: allocation.locked ? "lock.fill" : "lock.open")
                        }.accessibilityLabel("Fijar porcentaje de \(allocation.symbol)")
                        Button { model.removeAllocation(allocation.symbol) } label: {
                            Image(systemName: "minus.circle")
                        }.accessibilityLabel("Quitar \(allocation.symbol)")
                    }
                    Slider(value: Binding(
                        get: { Double(allocation.percent) },
                        set: { model.setPercent(Int($0), for: allocation.symbol) }
                    ), in: 0...Double(max(1, model.maximumPercent(for: allocation.symbol))), step: 1)
                    .disabled(allocation.locked || model.allocations.count == 1)
                    .accessibilityLabel("Porcentaje de \(allocation.symbol)")
                    Text(allocation.percent == 0 ? "0% · no compra" :
                            "\(money((decimalInput(monthlyAmount) ?? 0) * Double(allocation.percent) / 100)) de tu aporte")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Button { choosingAction = true } label: {
                Label("Agregá un activo", systemImage: "plus")
            }.disabled(account.catalog.isEmpty || model.allocations.count >= 20)
            if !model.allocations.isEmpty {
                HStack {
                    Button("Repartir igual") { model.equalize() }
                    Spacer()
                    Text("Total asignado 100%").font(.subheadline.weight(.medium))
                }
            }
        }
    }

    private func review(_ preview: CopilotPreview) -> some View {
        Group {
            HStack(spacing: 20) {
                Toggle("Modo proyector", isOn: $hidden)
                    .font(.subheadline)
                Button("Editar") {
                    acknowledged = false
                    approved = false
                    model.edit()
                    receipt = nil
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .disabled(model.validating)
            }
            .id("copilot.top")

            summaryCard(preview)
            riskCard(preview.risk)
            if mode == .liquidity, let comparison = preview.comparison {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Comparación a \(comparison.days) días").font(.headline)
                    ForEach([comparison.caucion, comparison.fund], id: \.label) { item in
                        Text(item.label).font(.subheadline.weight(.medium))
                        if let tna = item.tna { metric("TNA estimada", percent(tna)) }
                        else { Text("Sin dato de tasa").font(.caption) }
                        if let net = item.net { metric("Rendimiento estimado", money(net)) }
                        Text(item.source).font(.caption2).foregroundStyle(.secondary)
                    }
                }.padding(16).panel()
            }

            Toggle("Leí el análisis de riesgo y la pregunta de control", isOn: $acknowledged)
                .font(.subheadline)
                .disabled(approved)

            if let id = preview.validationId {
                validationPanel(id: id)
            }

            if let receipt {
                Text("Orden \(receipt.orderId) · \(receipt.status)")
            } else if mode == .purchase, let estimate = model.validation?.items.first?.orderPreview {
                primaryButton("Revisar compra", enabled: acknowledged && !model.validating) {
                    let draft = OrderDraft(symbol: estimate.symbol, side: estimate.side, quantity: estimate.quantity,
                                           limitPrice: decimalInput(limit))
                    reviewed = ReviewedOrder(draft: draft, estimate: estimate)
                }
            } else if mode != .purchase || preview.mcpSource == "mcp_iol" {
                primaryButton(approved ? "Simulación aprobada" : "Aprobar simulación",
                              enabled: acknowledged && !approved && model.validation?.items.allSatisfy { $0.status == "valid" } == true) { approved = true }
            }

            detailCard(preview)
        }
    }

    private func summaryCard(_ preview: CopilotPreview) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Heading("Tu resumen")
            if mode != .purchase {
                if let income = preview.simulatedIncomeArs, income > 0 { metric("Ingreso simulado", money(income)) }
                metric(mode == .monthly ? "Aporte del mes" : "Efectivo simulado", money(preview.inputArs))
            }
            if mode != .liquidity {
                Divider()
                Text("Compras propuestas").font(.subheadline.weight(.semibold))
                if preview.orders.isEmpty {
                    Text("Sin compras propuestas")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                }
                ForEach(preview.orders) { order in
                    metric("\(order.units) × \(order.symbol)", money(order.validatedCostArs))
                }
            }
            if mode != .purchase {
                Divider()
                let destination = preview.sweep.destination
                let title = if mode == .monthly {
                    destination == nil ? "Vuelto sin colocar" : "Vuelto a \(preview.sweep.label)"
                } else {
                    destination == nil ? "Efectivo sin colocar" : "Efectivo a \(preview.sweep.label)"
                }
                metric(title, money(preview.sweep.amountArs))
                if preview.sweep.amountArs > 0 || !preview.orders.isEmpty {
                    let investedPercent = 100 * preview.investedArs / preview.inputArs
                    Text("Invertido: \(money(preview.investedArs)) (\(percent(investedPercent))) · Vuelto a \(preview.sweep.label): \(money(preview.sweep.amountArs)) (\(percent(100 - investedPercent)))")
                        .font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .panel()
    }

    private func riskCard(_ risk: CopilotPreview.Risk) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("El Abogado del Diablo")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Label(risk.levelLabel, systemImage: "exclamationmark.shield")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Pregunta de control")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.accent)
                Text(mask(risk.devilsQuestion))
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .panel(fill: Palette.mist, shadow: false)

            DisclosureGroup("Ver análisis de riesgo") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(mask(risk.dictamen))
                    ForEach(risk.warnings) { warning in
                        Divider()
                        Text(warning.titulo).fontWeight(.semibold)
                        Text(mask(warning.text)).foregroundStyle(Palette.muted)
                    }
                }
                .font(.subheadline)
                .padding(.top, 9)
            }
            .font(.subheadline.weight(.medium))
        }
        .padding(16)
        .panel()
    }

    private func detailCard(_ preview: CopilotPreview) -> some View {
        DisclosureGroup("Detalle del plan") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Simulación \(preview.scenarioDate) · Mercado \(preview.marketDate)")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
                metric("Invertido en activos", money(preview.investedArs))
                metric("Patrimonio proyectado", money(preview.projectedArs))

                if let quotes = preview.quotes, !quotes.isEmpty {
                    Divider()
                    Text("Cotizaciones de referencia").font(.headline)
                    ForEach(quotes) { quote in
                        metric(quote.symbol, money(quote.unitPriceArs))
                        Text("\(quote.sourceLabel) · \(quote.priceType)")
                            .font(.caption)
                            .foregroundStyle(Palette.muted)
                        if let timestamp = quote.timestamp {
                            Text(timestamp)
                                .font(.caption2)
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }

                ForEach(preview.orders) { order in
                    metric("Precio por lote · \(order.symbol)", money(order.pricePerLotArs))
                }
                ForEach(Array(preview.planNotes.enumerated()), id: \.offset) { _, note in
                    Text(mask(note)).font(.caption).foregroundStyle(Palette.muted)
                }

                if mode != .purchase, let rate = preview.sweep.tnaPct {
                    Divider()
                    let days = preview.sweep.days
                    metric(days == 1 ? "TNA · 1 día" : "TNA · \(days) días", percent(rate))
                    metric("Rendimiento estimado", money(preview.sweep.netArs))
                    Text(preview.rateSource).font(.caption).foregroundStyle(Palette.muted)
                }
                if mode != .purchase {
                    ForEach(Array(preview.sweep.notes.enumerated()), id: \.offset) { _, note in
                        Text(mask(note)).font(.caption).foregroundStyle(Palette.muted)
                    }
                }

                if let protection = preview.protection {
                    Divider()
                    Text("Protección simulada").font(.headline)
                    metric("Stop Loss · −\(percent(protection.stopLoss.distanciaPct))", money(protection.stopLoss.precio))
                    metric("Take Profit · +\(percent(protection.takeProfit.distanciaPct))", money(protection.takeProfit.precio))
                    Text(protection.metodo).font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .padding(.top, 10)
        }
        .font(.subheadline.weight(.medium))
        .padding(16)
        .panel()
    }

    private func validationPanel(id: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Validación en IOL")
                .font(.headline)
            Text("Comprobá las compras y el destino del efectivo contra el saldo disponible.")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
            primaryButton(model.validating ? "Validando…" : "Validar en IOL",
                          enabled: !model.validating && receipt == nil && model.validation == nil) { validate(id) }
            if let validationFailure = model.validationFailure {
                Text(validationFailure).font(.subheadline).foregroundStyle(Palette.muted)
            }
            if let validation = model.validation {
                ForEach(validation.items) { item in
                    Divider()
                    HStack {
                        Text(item.label)
                        Spacer()
                        Text(item.statusLabel).fontWeight(.medium)
                            .foregroundStyle(item.status == "valid" ? Color.green : Palette.ink)
                    }.font(.subheadline)
                    if let message = item.message { Text(message).font(.caption) }
                    if item.status == "requires_ddjj" {
                        Button("Leer declaración jurada") {
                            Task {
                                do { declaration = try await account.service.declaration(item.label) }
                                catch { model.validationFailure = error.localizedDescription }
                            }
                        }
                    }
                    if let total = item.totalArs {
                        metric("Total informado", money(total))
                    }
                }
            }
        }
        .padding(16)
        .panel()
    }

    private func validate(_ id: String) {
        validationTask = Task { await model.validate(id, using: account.service); await account.refresh() }
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType = .decimalPad) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            TextField(title, text: text)
                .keyboardType(keyboard)
                .font(.body.monospacedDigit())
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line) }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.ink)
        } label: {
            Text(title).foregroundStyle(Palette.muted)
        }
        .font(.subheadline)
    }

    private func primaryButton(_ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.body.weight(.medium))
                .foregroundStyle(enabled ? .white : Palette.muted)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(enabled ? Palette.accent : Palette.mist, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func estimate() {
        guard account.mode != .unconfigured else { return }
        model.failure = nil
        acknowledged = false
        approved = false
        let input: CopilotRequest
        switch mode {
        case .monthly, .liquidity:
            guard let amount = decimalInput(mode == .monthly ? monthlyAmount : liquidityAmount), amount > 0 else {
                model.failure = "Ingresá un monto mayor a cero."
                return
            }
            if mode == .monthly && (model.allocations.isEmpty || model.allocatedPercent == 0) {
                model.failure = "Agregá una acción y asigná un porcentaje para calcular."
                return
            }
            input = CopilotRequest(mode: mode, amount: amount,
                                   targets: mode == .monthly ? model.allocations : nil,
                                   destination: mode == .liquidity ? destination : nil)
        case .purchase:
            guard !symbol.isEmpty else {
                model.failure = "Elegí un activo."
                return
            }
            guard let count = Int(quantity), count > 0 else {
                model.failure = "Ingresá una cantidad entera mayor a cero."
                return
            }
            let limitText = limit.trimmingCharacters(in: .whitespacesAndNewlines)
            let price = limitText.isEmpty ? nil : decimalInput(limitText)
            if !limitText.isEmpty && (price ?? 0) <= 0 {
                model.failure = "Revisá el precio límite."
                return
            }
            input = CopilotRequest(mode: mode, symbol: symbol, quantity: count, limitPrice: price)
        }

        calculation = Task { await model.estimate(input, using: account.service) }
    }

    private func money(_ amount: Double) -> String {
        hidden ? "ARS •••" : currencyText(amount, "ARS")
    }

    private func percent(_ amount: Double) -> String {
        (amount / 100).formatted(.percent.precision(.fractionLength(0...2)).locale(Self.ar))
    }

    private func mask(_ text: String) -> String {
        guard hidden else { return text }
        return text.replacingOccurrences(of: #"\$[\s\u00A0]*-?\d[\d.,]*"#,
                                         with: "•••", options: .regularExpression)
    }
}
