import SwiftUI

struct ManualOrderForm: View {
    @EnvironmentObject private var account: AccountViewModel
    @StateObject private var model = ManualOrderViewModel()
    let hidden: Bool

    init(hidden: Bool, initialSymbol: String = "") {
        self.hidden = hidden
        _model = StateObject(wrappedValue: ManualOrderViewModel(symbol: initialSymbol))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EvaEyebrow("Ticket de operación")
            Text("Orden manual").font(.system(.title2, weight: .bold))
            EvaOperationSteps(current: model.result != nil ? 3 : model.executing ? 2 : model.reviewed != nil ? 1 : 0)
            EvaEyebrow("Símbolo")
            TextField("Símbolo", text: $model.symbol, prompt: Text("Símbolo").foregroundStyle(Palette.muted))
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .textFieldStyle(EvaTextFieldStyle())
                .accessibilityIdentifier("manual.symbol")
            HStack(spacing: 5) {
                ForEach(OrderSide.allCases, id: \.self) { side in
                    Button { model.side = side } label: {
                        HStack(spacing: 7) {
                            Image(systemName: side == .buy ? "arrow.down.left" : "arrow.up.right")
                            Text(side == .buy ? "Comprar" : "Vender")
                        }
                        .font(.system(.subheadline, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(model.side == side ? Color.white : Palette.muted)
                        .background(model.side == side ? (side == .buy ? Palette.positive : Palette.danger) : Palette.mist,
                                    in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(model.side == side ? .isSelected : [])
                        .accessibilityIdentifier("manual.side.\(side.rawValue)")
                }
            }.padding(4).background(Palette.mist, in: RoundedRectangle(cornerRadius: 12))
            Toggle("Ingresar cantidad de nominales", isOn: $model.useQuantity)
                .font(.subheadline)
            EvaEyebrow(model.useQuantity ? "Nominales" : "Monto")
            TextField(model.useQuantity ? "Cantidad de nominales" : "Monto en la moneda del activo", text: $model.size, prompt: Text(model.useQuantity ? "Cantidad de nominales" : "Monto en la moneda del activo").foregroundStyle(Palette.muted))
                .keyboardType(.decimalPad).textFieldStyle(EvaTextFieldStyle())
                .accessibilityIdentifier("manual.size")
            EvaEyebrow("Precio límite · opcional")
            TextField("Precio límite (opcional)", text: $model.limit, prompt: Text("Precio límite (opcional)").foregroundStyle(Palette.muted))
                .keyboardType(.decimalPad).textFieldStyle(EvaTextFieldStyle())
            Text("La moneda, el precio y las cantidades finales se muestran en la revisión.")
                .font(.caption).foregroundStyle(Palette.muted)
            if let error = model.error { Text(error).font(.subheadline) }
            if let result = model.result { ExecutionSummary(run: result, hidden: hidden) }
            Button(model.reviewing ? "Revisando…" : "Revisar") {
                Task { await model.review(using: account.service) }
            }
            .buttonStyle(EvaButtonStyle(expand: true))
            .disabled(model.input == nil || account.mode != .live || model.reviewing || model.executing)
            .accessibilityIdentifier("manual.review")
        }
        .disabled(model.reviewing || model.executing)
        .task { loadUITestProposal() }
        .sheet(item: $model.reviewed) { proposal in
            OperationProposalScreen(model: model, reviewed: proposal, hidden: hidden) {
                await model.review(using: account.service)
            }.id(proposal.id)
        }
    }

    private func loadUITestProposal() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["IOL_UI_TESTING"] == "1", let json = environment["IOL_UI_TEST_PROPOSAL"] {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            if let proposal = try? decoder.decode(OperationProposal.self, from: Data(json.utf8)) {
                model.reviewed = ReviewedOperationProposal(proposal)
            }
        }
        #endif
    }
}

struct OperationProposalScreen: View {
    @EnvironmentObject private var account: AccountViewModel
    @ObservedObject var model: ManualOrderViewModel
    @State private var acknowledged = false
    let reviewed: ReviewedOperationProposal
    let hidden: Bool
    let refresh: () async -> Void

    var body: some View {
        SheetScaffold(title: reviewed.proposal.play.title) {
            let proposal = reviewed.proposal
            EvaOperationSteps(current: model.result != nil ? 3 : 2)
            if let result = model.result {
                ExecutionSummary(run: result, hidden: hidden)
            } else {
                if proposal.play.id == "manual" {
                    Text("Revisá qué estás por operar, cuánto dinero necesitás y qué riesgos asumís antes de confirmar.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                } else if !proposal.warning.isEmpty {
                    Text(InvestorCopy.message(proposal.warning)).font(.subheadline)
                }
                if let fx = proposal.fx {
                    LabeledContent("Ganancia estimada", value: balanceText(fx.netArs, currency: "ARS", hidden: hidden))
                    if let percent = fx.netPct { Text("Neto estimado: \(numberText(percent))%").font(.caption) }
                }
                ForEach(Array(proposal.orders.enumerated()), id: \.offset) { _, order in
                    OperationSummary(order: order, hidden: hidden)
                        .padding(12).panel(shadow: false)
                }
                ForEach(Array(proposal.checks.enumerated()), id: \.offset) { _, check in
                    VStack(alignment: .leading, spacing: 5) {
                        Label(InvestorCopy.message(check.title), systemImage: check.level == "red" ? "xmark.octagon" : "info.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(check.level == "red" ? Palette.danger : Palette.ink)
                        Text(InvestorCopy.message(check.detail)).font(.subheadline).foregroundStyle(Palette.muted)
                    }.padding(12).panel(fill: Palette.mist, shadow: false)
                }
                if proposal.play.id == "manual" {
                    ForEach(Array(proposal.orders.enumerated()), id: \.offset) { _, order in
                        if order.side == "buy" {
                            RetailPurchaseReview(order: order, proposal: proposal, overview: account.overview, hidden: hidden)
                        }
                    }
                } else if let cost = proposal.breakevenPct {
                    Text("Comprar y vender tiene un costo orientativo de \(numberText(cost))% en total. Revisá los costos antes de confirmar.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                EvaCard(title: "Antes de confirmar", icon: "checklist") {
                    Text(proposal.play.id == "manual" && proposal.orders.contains(where: { $0.side == "buy" })
                         ? "Usá dinero que puedas mantener invertido y verificá que una baja no comprometa tus gastos. Confirmá que entendés qué activo comprás y evitá concentrar todo en una sola inversión."
                         : "Comprobá el símbolo, el importe, la moneda y el precio. Una orden enviada puede ejecutarse total o parcialmente.")
                        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Toggle("Entendí los costos y riesgos y quiero enviar la orden", isOn: $acknowledged)
                        .toggleStyle(EvaCheckboxStyle()).disabled(model.executionAttempted)
                        .accessibilityIdentifier("order.acknowledgement")
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let expired = context.date >= reviewed.expiresAt
                    VStack(alignment: .leading, spacing: 8) {
                        Text(expired ? "Esta revisión venció. Volvé a revisar para ver precios actualizados."
                             : "Te quedan \(max(1, Int(ceil(reviewed.expiresAt.timeIntervalSince(context.date))))) segundos para confirmar estos valores. Después tendrás que actualizar los precios.")
                            .font(.caption).foregroundStyle(Palette.muted)
                        if expired {
                            Button(model.reviewing ? "Actualizando precios…" : "Actualizar precios y revisar de nuevo") {
                                acknowledged = false
                                Task { await refresh() }
                            }
                            .buttonStyle(EvaButtonStyle(variant: .secondary, expand: true))
                            .disabled(model.reviewing || model.executing || model.executionAttempted)
                            .accessibilityIdentifier("order.refresh")
                        }
                        Button(model.executing ? "Enviando…" : proposal.orders.count == 1 ? "Confirmar y enviar orden" : "Confirmar y enviar órdenes") {
                            Task {
                                await model.execute(reviewed, acknowledged: acknowledged, using: account.service)
                                await account.refresh()
                            }
                        }
                        .buttonStyle(EvaButtonStyle(expand: true))
                        .disabled(!acknowledged || !proposal.allowsExecution || expired || !account.ordersEnabled
                                  || model.executing || model.executionAttempted)
                        .accessibilityIdentifier("manual.execute")
                    }
                }
            }
            if let error = model.error { Text(error).font(.subheadline) }
        }
        .interactiveDismissDisabled(model.executing || model.reviewing)
    }
}

private struct RetailPurchaseReview: View {
    let order: SimulatorOrder
    let proposal: OperationProposal
    let overview: SimulatorOverview?
    let hidden: Bool

    private var analysis: RetailOrderAnalysis {
        RetailOrderAnalysis(order: order, referenceRoundTripPct: proposal.breakevenPct, overview: overview)
    }
    private var currency: String { order.currency ?? "" }

    var body: some View {
        EvaCard(title: "Cómo impacta en tu dinero", subtitle: "Tu compra en números", icon: "wallet.bifold") {
            Text("El precio límite fija hasta qué precio aceptás comprar. El importe total contempla cómo cotiza este título y la cantidad propuesta. Todavía no se envió la orden.")
                .font(.subheadline)
            if analysis.grossAmount != nil {
                moneyRow("Importe de la compra", analysis.grossAmount)
                moneyRow("Costo estimado al comprar", analysis.entryCost)
                moneyRow("Total estimado a debitar", analysis.estimatedDebit, emphasized: true)
                if analysis.entryCost == nil {
                    Text("Todavía no hay una estimación de costos. El importe de la compra no incluye esos cargos.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                if let remaining = analysis.remainingCash {
                    moneyRow("Dinero disponible después", remaining)
                    if remaining < 0 {
                        Label("El saldo disponible no alcanzaría con estos costos estimados. Revisá el importe.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Palette.danger)
                    }
                }
                if let cashUse = analysis.cashUsePct {
                    Text("Esta compra usaría aproximadamente \(percentage(cashUse)) de tu dinero disponible en esta moneda.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                if let share = analysis.portfolioSharePct {
                    Text("Después de comprar, \(order.symbol) representaría cerca de \(percentage(share)) del valor actual de tu cuenta. Es una referencia sin cambios de precio ni costos; revisá cuánto querés concentrar en un solo activo.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
            } else {
                Text("Falta un importe o una moneda confirmada para estimar el costo total. Revisá estos datos antes de decidir.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
        }.accessibilityIdentifier("review.money-impact")

        if !analysis.scenarios.isEmpty {
            EvaCard(title: "Si el precio sube o baja", subtitle: "Ejemplos para entender el riesgo", icon: "chart.xyaxis.line") {
                Text("Qué pasaría si compraras toda la cantidad propuesta y luego la vendieras a estos precios. Son ejemplos, no una previsión de lo que va a pasar.")
                    .font(.subheadline)
                ForEach(analysis.scenarios) { scenario in
                    VStack(alignment: .leading, spacing: 8) {
                        EvaBadge(text: scenarioTitle(scenario.changePct), tone: scenario.changePct < 0 ? .danger : scenario.changePct > 0 ? .positive : .neutral)
                        moneyRow("Resultado antes de costos", scenario.grossResult)
                        if scenario.netResult != nil {
                            moneyRow("Resultado con costos estimados", scenario.netResult, emphasized: true)
                        }
                    }
                    if scenario.id != analysis.scenarios.last?.id { Divider() }
                }
                if let rise = analysis.breakEvenRisePct {
                    Text("Para recuperar los costos de comprar y vender, el precio tendría que subir aproximadamente \(numberText(rise))%. Si el precio no cambia, igual hay costos.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                } else {
                    Text("Los resultados mostrados no descuentan costos porque todavía no hay una estimación disponible.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                DisclosureGroup("Cómo leer estos ejemplos") {
                    VStack(alignment: .leading, spacing: 10) {
                        if let reference = analysis.referenceRoundTripPct {
                            Text("El costo orientativo de comprar y vender es \(numberText(reference))% en total. Para estos ejemplos se reparte por mitades: una al comprar y otra al vender, sobre el importe de cada operación.")
                        }
                        Text("Se supone que se compra y vende toda la cantidad. No se incluyen impuestos personales ni cambios en las tarifas. Los resultados reales dependen del precio conseguido y de los cargos finales.")
                    }.font(.subheadline).foregroundStyle(Palette.muted).padding(.top, 8)
                }.font(.subheadline)
            }.accessibilityIdentifier("review.scenarios")
        }

        EvaCard(title: "Qué puede salir distinto", icon: "exclamationmark.triangle") {
            if let change = order.dayChangePct, change.isFinite {
                Text("El precio varió \(numberText(change))% hoy. Ese movimiento no indica por sí solo si ahora conviene comprar.")
                    .font(.subheadline)
            }
            Label("El precio puede caer y podés perder parte del dinero invertido.", systemImage: "arrow.down.right")
            Label("Si no hay quien venda al precio que aceptás, la compra puede hacerse solo en parte o no concretarse.", systemImage: "hourglass")
            Label("La revisión de la orden no evalúa si la empresa o el activo están caros o baratos. Para decidir, también necesitás entender el negocio, sus riesgos y tu plazo de inversión.", systemImage: "magnifyingglass")
            Link("Más sobre las órdenes con precio límite", destination: URL(string: "https://iol.invertironline.com/User/Articulo?articleId=4405703375131")!)
                .font(.caption)
        }
        .font(.subheadline).accessibilityIdentifier("review.risks")

        EvaCard(title: "Cómo se intenta cuidar tu compra", icon: "shield.lefthalf.filled") {
            Text("Si la compra se concreta, se intenta preparar estas ventas sobre la cantidad comprada:")
            Label("Ante una caída del 3%: intentar vender para reducir la pérdida.", systemImage: "arrow.down.right")
            Label("Ante una suba del 5%: intentar vender para tomar la ganancia.", systemImage: "arrow.up.right")
            Text("Los porcentajes se calculan sobre el precio al que finalmente compraste. Después de enviar la orden, revisá en Actividad si ambas ventas de protección quedaron preparadas.")
                .foregroundStyle(Palette.muted)
            Text("La vigilancia de caídas necesita que Brújula siga funcionando en la computadora. Si se apaga o pierde conexión, puede dejar de actuar.")
                .foregroundStyle(Palette.muted)
            Text("Estas medidas no garantizan vender ni limitan la pérdida al 3%: el precio puede saltar o puede no haber compradores. Los costos también reducen el resultado.")
                .foregroundStyle(Palette.muted)
            Link("Entender la venta ante una caída", destination: URL(string: "https://iol.invertironline.com/User/Articulo?articleId=4405703353371")!)
                .font(.caption)
        }
        .font(.subheadline).accessibilityIdentifier("review.protections")
    }

    private func moneyRow(_ title: String, _ amount: Double?, emphasized: Bool = false) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).fixedSize()
                Spacer(minLength: 4)
                Text(balanceText(amount, currency: currency, hidden: hidden)).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(balanceText(amount, currency: currency, hidden: hidden)).monospacedDigit()
            }
        }
        .font(.subheadline.weight(emphasized ? .semibold : .regular))
        .accessibilityElement(children: .combine)
    }

    private func percentage(_ value: Double) -> String { hidden ? "••••" : numberText(value) + "%" }
    private func scenarioTitle(_ change: Double) -> String {
        change < 0 ? "Si baja \(numberText(-change))%" : change > 0 ? "Si sube \(numberText(change))%" : "Si el precio no cambia"
    }
}

struct SimulatorHoldings: View {
    let positions: [SimulatorOverview.Position]
    let hidden: Bool

    var body: some View {
        if positions.isEmpty {
            EmptyPanel(icon: "chart.pie", title: "Sin inversiones para mostrar")
        } else {
            if let total = positionTotal {
                EvaCard(title: "Distribución de tenencias", subtitle: "Cartera", icon: "chart.pie") {
                    ForEach(positions) { position in
                        if let value = position.valueArs {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(position.symbol).font(.system(.caption, design: .monospaced, weight: .semibold))
                                    Spacer()
                                    Text(hidden ? "••••" : numberText(value / total * 100) + "%")
                                        .font(.system(.caption, design: .monospaced))
                                }
                                GeometryReader { proxy in
                                    Capsule().fill(Palette.lavender)
                                    Capsule().fill(Palette.accent).frame(width: hidden ? 0 : proxy.size.width * value / total)
                                }.frame(height: 5).accessibilityHidden(true)
                            }
                        }
                    }
                    Text("Sobre el valor de las posiciones, sin incluir efectivo.")
                        .font(.caption2).foregroundStyle(Palette.muted)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(positions) { position in
                    VStack(alignment: .leading, spacing: 5) {
                        LabeledContent(position.symbol,
                                       value: balanceText(position.valueArs, currency: "ARS", hidden: hidden))
                            .font(.system(.headline, design: .monospaced))
                        if let type = position.type, !type.isEmpty { Text(type).font(.caption) }
                        if let protected = position.protected {
                            EvaBadge(text: protected ? "Protegida" : "Sin protección", tone: protected ? .positive : .warning,
                                     icon: protected ? "checkmark.shield" : "shield")
                        }
                        LabeledContent("Nominales", value: hidden ? "••••" : position.quantity.map(numberText) ?? "—")
                        LabeledContent("Resultado", value: balanceText(position.pnlArs, currency: "ARS", hidden: hidden))
                    }.font(.subheadline)
                    if position.id != positions.last?.id { Divider() }
                }
            }.padding(14).panel()
        }
    }
    private var positionTotal: Double? {
        let values = positions.compactMap(\.valueArs)
        guard values.count == positions.count, values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let total = values.reduce(0, +)
        return total > 0 ? total : nil
    }

}

struct AccountOperations: View {
    @EnvironmentObject private var account: AccountViewModel
    @State private var target: CancellationTarget?
    @State private var cancelling: String?
    @State private var message: String?
    let hidden: Bool

    private struct CancellationTarget: Identifiable { let id, symbol: String; var runId: String? = nil }

    var body: some View {
        BackendStatus()
        if let data = account.overview {
            Heading("Órdenes abiertas")
            if data.openOrders.isEmpty { Text("Sin órdenes abiertas").foregroundStyle(Palette.muted) }
            ForEach(Array(data.openOrders.enumerated()), id: \.offset) { _, order in
                VStack(alignment: .leading, spacing: 10) {
                    OperationSummary(order: order, hidden: hidden)
                    if let id = order.orderId {
                        Button(cancelling == id ? "Cancelando…" : "Cancelar orden") {
                            target = CancellationTarget(id: id, symbol: order.symbol)
                        }
                        .buttonStyle(EvaButtonStyle(variant: .secondary))
                        .disabled(cancelling != nil || !account.ordersEnabled)
                    }
                }.padding(14).panel()
            }
            if let message { Text(message).font(.subheadline) }
            Heading("Actividad de operaciones")
            if data.runs.isEmpty { Text("Sin operaciones para mostrar").foregroundStyle(Palette.muted) }
            ForEach(data.runs) { run in
                VStack(alignment: .leading, spacing: 10) {
                    ExecutionSummary(run: run, hidden: hidden)
                    if run.status == "open", let id = run.runId {
                        Button(run.kind == "fx" ? "Vender lo que quedó en pesos" : "Cerrar operación") {
                            target = CancellationTarget(id: id, symbol: run.playTitle ?? "operación", runId: id)
                        }
                        .buttonStyle(EvaButtonStyle(variant: .secondary))
                        .disabled(cancelling != nil || !account.ordersEnabled)
                    }
                }
            }
            if let error = data.lastError, !error.isEmpty {
                Text(InvestorCopy.message(error)).font(.caption).foregroundStyle(Palette.muted)
            }
            Text("Actualizado: " + data.updatedAt).font(.caption).foregroundStyle(Palette.muted)
        } else {
            EmptyPanel(icon: "doc.text", title: "Actividad no disponible")
        }
        Button("Actualizar") { Task { await account.refresh() } }.disabled(account.loading)
        .alert(item: $target) { item in
            Alert(title: Text(item.runId == nil ? "Cancelar orden \(item.id)" : "Cerrar operación"),
                  message: Text(item.runId == nil ? "Se solicitará cancelar la orden de \(item.symbol)." : "Se enviarán las órdenes de cierre de \(item.symbol)."),
                  primaryButton: .destructive(Text(item.runId == nil ? "Cancelar orden" : "Cerrar operación")) {
                      cancelling = item.id
                      message = nil
                      Task {
                          defer { cancelling = nil }
                          do {
                              if let id = item.runId {
                                  let result = try await account.closeRun(id)
                                  message = "Operación: \(operationStatusText(result.status))"
                              } else {
                                  let result = try await account.cancelOrder(item.id)
                                  message = "Orden \(result.orderId): \(operationStatusText(result.status))"
                              }
                          } catch { message = error.localizedDescription }
                      }
                  }, secondaryButton: .cancel(Text("Volver")))
        }
    }
}

private struct OperationSummary: View {
    let order: SimulatorOrder
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(order.symbol + " · " + (order.side == "buy" ? "Compra" : order.side == "sell" ? "Venta" : order.side))
                .font(.headline)
            if let id = order.orderId { Text("Orden " + id).font(.caption) }
            LabeledContent("Estado", value: operationStatusText(order.status))
            LabeledContent("Cantidad de títulos", value: hidden ? "••••" : order.quantity.map(numberText) ?? "—")
            if let currency = order.currency {
                LabeledContent("Precio límite", value: balanceText(order.limitPrice, currency: currency, hidden: hidden))
                LabeledContent("Monto", value: balanceText(order.amount, currency: currency, hidden: hidden))
            } else {
                // Open orders do not include currency; do not assume ARS for a dollar security.
                LabeledContent("Precio límite", value: hidden ? "••••" : order.limitPrice.map(numberText) ?? "—")
            }
            if let term = order.settlementTerm ?? order.term {
                LabeledContent("Liquidación", value: settlementDescription(term))
            }
            if let reason = order.reason, !reason.isEmpty { Text(InvestorCopy.message(reason)).foregroundStyle(Palette.muted) }
            if let message = order.message, !message.isEmpty { Text(InvestorCopy.message(message)).foregroundStyle(Palette.muted) }
        }.font(.subheadline)
    }

    private func settlementDescription(_ term: String) -> String {
        switch term.uppercased() {
        case "T0": "Contado inmediato"
        case "T1": "Próximo día hábil"
        case "T2": "En 2 días hábiles"
        default: term
        }
    }
}

struct ExecutionSummary: View {
    let run: SimulatorRun
    let hidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(run.playTitle ?? "Resultado de la operación").font(.headline)
            Text(operationStatusText(run.status)).font(.subheadline.weight(.medium))
            if let date = run.createdAt { Text(date).font(.caption).foregroundStyle(Palette.muted) }
            ForEach(Array((run.orders ?? []).enumerated()), id: \.offset) { _, order in
                OperationSummary(order: order, hidden: hidden)
            }
            ForEach(Array((run.notes ?? []).enumerated()), id: \.offset) { _, note in
                Text(InvestorCopy.message(note)).font(.caption).foregroundStyle(Palette.muted)
            }
            if let result = run.pnlNetArs {
                LabeledContent("Resultado neto", value: balanceText(result, currency: "ARS", hidden: hidden))
                    .font(.subheadline)
            }
        }.padding(14).panel()
    }
}
