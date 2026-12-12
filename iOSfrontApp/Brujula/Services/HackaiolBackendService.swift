import Foundation

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct HackaiolBackendService: IOLBackendServiceProtocol {
    private struct Failure: Decodable { let error: String }
    private struct Execute: Encodable { let proposalId: String; let acknowledged: Bool }
    private struct Cancel: Encodable { let orderId: String }
    private struct Close: Encodable { let runId: String }
    private struct Empty: Encodable {}
    private let address: String
    private let session: URLSession

    init(address: String = "http://127.0.0.1:8766", session: URLSession? = nil) {
        self.address = address
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            self.session = URLSession(configuration: config, delegate: RejectRedirects(), delegateQueue: nil)
        }
    }

    private func fetch<Response: Decodable>(_ path: String, body: Data? = nil,
                                            timeout: TimeInterval = 25) async throws -> Response {
        guard let url = URL(string: address), url.scheme == "http",
              let host = url.host, ["localhost", "127.0.0.1"].contains(host),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/" else {
            throw BackendFailure(message: "No pudimos conectar tu cuenta en este dispositivo. Revisá la conexión con Brújula en la computadora.")
        }
        var request = URLRequest(url: url.appending(path: path))
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = timeout
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code != .cancelled {
            throw BackendFailure(message: "No pudimos actualizar tu cuenta. Volvé a intentarlo en unos momentos.")
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let failure = try? decoder.decode(Failure.self, from: data)
            throw BackendFailure(message: failure.map { InvestorCopy.message($0.error) } ?? "No pudimos completar la solicitud. Volvé a intentarlo.")
        }
        do { return try decoder.decode(Response.self, from: data) }
        catch { throw BackendFailure(message: "No pudimos leer la información de tu cuenta. Intentá actualizarla; si el problema continúa, contactá a soporte.") }
    }

    private func post<Response: Decodable>(_ path: String, _ body: some Encodable,
                                           timeout: TimeInterval = 25) async throws -> Response {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try await fetch(path, body: encoder.encode(body), timeout: timeout)
    }

    func health() async throws -> SimulatorHealth {
        let health: SimulatorHealth = try await fetch("health")
        if ["mcp_mock", "mcp_iol"].contains(health.mode) {
            throw BackendFailure(message: "La conexión con Brújula necesita actualizarse. Reiniciá la sesión en la computadora y volvé a intentar.")
        }
        guard health.usesOfficialAPI else {
            throw BackendFailure(message: health.mode == "mock"
                                 ? "Todavía no hay una cuenta habilitada para consultar u operar. Iniciá tu sesión de Brújula."
                                 : "No pudimos verificar la conexión con tu cuenta. Reiniciá tu sesión de Brújula.")
        }
        return health
    }

    func mode() async throws -> BackendMode {
        _ = try await health()
        return .live
    }

    func overview() async throws -> SimulatorOverview {
        let overview: SimulatorOverview = try await fetch("v1/sim/overview")
        guard overview.mode == "sim" else {
            throw BackendFailure(message: "No se muestran cuentas de demostración.")
        }
        return overview
    }

    func proposeManual(_ input: ManualOrderInput) async throws -> ReviewedOperationProposal {
        guard input.isValid else { throw BackendFailure(message: "Revisá el símbolo, el monto o la cantidad y el precio límite.") }
        _ = try await health()
        let started = Date()
        let proposal: OperationProposal = try await post("v1/event/propose", input)
        guard proposal.play.id == "manual" else { throw unsupported }
        return ReviewedOperationProposal(proposal, requestStartedAt: started)
    }

    func executeProposal(_ reviewed: ReviewedOperationProposal, acknowledged: Bool) async throws -> SimulatorRun {
        guard acknowledged, reviewed.proposal.allowsExecution, !reviewed.isExpired else {
            throw BackendFailure(message: "Confirmá una propuesta vigente y sin bloqueos antes de ejecutar.")
        }
        let health = try await health()
        guard health.ordersEnabled == true else {
            throw BackendFailure(message: "Esta cuenta permite consultar, pero todavía no enviar órdenes.")
        }
        guard !reviewed.isExpired else { throw BackendFailure(message: "La propuesta venció. Revisá una nueva.") }
        return try await post("v1/event/execute", Execute(proposalId: reviewed.id, acknowledged: true), timeout: 90)
    }

    func cancelOrder(_ id: String) async throws -> SimulatorCancellation {
        guard !id.isEmpty else { throw BackendFailure(message: "Falta identificar la orden.") }
        let health = try await health()
        guard health.ordersEnabled == true else { throw BackendFailure(message: "La cuenta está en modo solo lectura.") }
        return try await post("v1/sim/cancel", Cancel(orderId: id))
    }

    func marketMovers(force: Bool) async throws -> MarketSnapshot {
        _ = try await health()
        let data: MarketSnapshot = force
            ? try await post("v1/sim/movers/scan", Empty(), timeout: 90)
            : try await fetch("v1/sim/movers", timeout: 90)
        _ = try await health()
        return data
    }

    func radar(force: Bool) async throws -> RadarSnapshot {
        _ = try await health()
        let data: RadarSnapshot = force
            ? try await post("v1/arb/scan", Empty(), timeout: 60)
            : try await fetch("v1/arb/radar", timeout: 60)
        _ = try await health()
        return data
    }

    func proposeFX(_ input: FXOrderInput) async throws -> ReviewedOperationProposal {
        guard input.isValid else { throw BackendFailure(message: "Ingresá un monto válido en la moneda indicada.") }
        _ = try await health()
        let started = Date()
        let proposal: OperationProposal = try await post("v1/arb/propose", input, timeout: 90)
        guard proposal.play.id == input.mode.rawValue else { throw unsupported }
        return ReviewedOperationProposal(proposal, requestStartedAt: started)
    }

    func closeRun(_ id: String) async throws -> SimulatorRun {
        guard !id.isEmpty else { throw BackendFailure(message: "Falta identificar la operación.") }
        let health = try await health()
        guard health.ordersEnabled == true else { throw BackendFailure(message: "La cuenta está en modo solo lectura.") }
        return try await post("v1/event/close", Close(runId: id), timeout: 90)
    }

    // The new backend does not expose these legacy endpoints. Do not fall back to its mock proxy.
    private var unsupported: BackendFailure { BackendFailure(message: "Esta función todavía no está disponible.") }
    func dashboard() async throws -> DashboardSnapshot { throw unsupported }
    func quotes() async throws -> [AssetQuote] { [] }
    func catalog() async throws -> [CatalogInstrument] { [] }
    func packs() async throws -> [InvestmentPack] { [] }
    func funds() async throws -> [Fund] { [] }
    func caucionRates() async throws -> [CaucionRate] { [] }
    func declaration(_ symbol: String) async throws -> Declaration { throw unsupported }
    func acceptDeclaration(_ symbol: String) async throws { throw unsupported }
    func detail(_ symbol: String) async throws -> AssetDetail { throw unsupported }
    func validate(_ order: OrderDraft) async throws -> OrderEstimate { throw unsupported }
    func place(_ reviewed: ReviewedOrder) async throws -> OrderReceipt { throw unsupported }
    func preview(_ input: CopilotRequest) async throws -> CopilotPreview { throw unsupported }
    func validateProposal(_ id: String) async throws -> CopilotValidation { throw unsupported }
}
