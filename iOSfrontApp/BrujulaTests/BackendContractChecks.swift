import Foundation

private final class StubProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, Data))!
    static var requests: [URLRequest] = []
    private static let lock = NSLock()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        Self.lock.unlock()
        do {
            let (code, data) = try Self.handler(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@main
struct BackendContractChecks {
    static let health = #"{"status":"ok","mode":"sim","source":"api_iol","orders_enabled":true}"#
    static let proposal = #"{"proposal_id":"pr-test","expires_in_s":60,"play":{"id":"manual","title":"Orden manual"},"orders":[{"symbol":"TESTD","side":"buy","quantity":1.5,"limit_price":12.5,"amount":18.75,"currency":"USD","status":"ok","since_event_pct":null,"day_change_pct":null,"stop":null,"take":null}],"checks":[],"warning":"Control del servidor","can_execute":true,"fx":null}"#

    static func body(_ request: URLRequest) throws -> [String: Any] {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                data.append(contentsOf: bytes.prefix(count))
            }
        }
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    static func mustFail(_ action: () async throws -> Void) async {
        do { try await action(); preconditionFailure("La operación debía estar bloqueada") }
        catch is BackendFailure {}
        catch { preconditionFailure("Error inesperado: \(error)") }
    }

    static func main() async throws {
        // Every HTTP request is intercepted. These tests never contact IOL or a running backend.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let service = HackaiolBackendService(session: session)
        let input = ManualOrderInput(symbol: "TESTD", side: .buy, amount: 20, quantity: nil, limitPrice: nil)
        StubProtocol.handler = { request in
            switch request.url!.path {
            case "/health":
                precondition(request.httpMethod == "GET")
                return (200, Data(health.utf8))
            case "/v1/event/propose":
                let json = try body(request)
                precondition(request.httpMethod == "POST" && json["play_id"] as? String == "manual")
                precondition(json["amount"] as? Double == 20 && json["quantity"] == nil)
                return (200, Data(proposal.utf8))
            case "/v1/event/execute":
                let json = try body(request)
                precondition(json["proposal_id"] as? String == "pr-test" && json["acknowledged"] as? Bool == true)
                return (200, Data(#"{"status":"executing"}"#.utf8))
            case "/v1/sim/cancel":
                let json = try body(request)
                precondition(json["order_id"] as? String == "000123")
                return (200, Data(#"{"order_id":"000123","status":"cancelled"}"#.utf8))
            case "/v1/sim/overview":
                return (200, Data(#"{"mode":"sim","orders_enabled":true,"equity_now_ars":12.5,"usd_valued_at_mep":null,"cash":{"t0":2.5,"t1":null,"usd":3},"positions":[],"open_orders":[{"order_id":"000123","symbol":"TESTD","side":"buy","status":"partial","quantity":1.5,"filled_quantity":0.5}],"protections":[],"runs":[],"fx":null,"updated_at":"test"}"#.utf8))
            case "/v1/sim/movers", "/v1/sim/movers/scan":
                precondition(request.httpMethod == (request.url!.path.hasSuffix("/scan") ? "POST" : "GET"))
                return (200, Data(#"{"updated_at":null,"event":null,"losers":[],"gainers":[],"rows":[],"notes":[],"scanning":true,"age_s":null}"#.utf8))
            case "/v1/arb/radar", "/v1/arb/scan":
                precondition(request.httpMethod == (request.url!.path.hasSuffix("/scan") ? "POST" : "GET"))
                return (200, Data(#"{"updated_at":null,"mep_ref":null,"fee_per_side_pct":null,"fee_source":null,"cheapest_buy":null,"best_sell":null,"opportunities":[],"rows":[],"notes":[],"scanning":true,"age_s":null}"#.utf8))
            case "/v1/arb/propose":
                let json = try body(request)
                precondition(json["mode"] as? String == "buy_usd" && json["amount_ars"] as? Double == 100)
                precondition(json["amount_usd"] == nil)
                return (200, Data(proposal.replacingOccurrences(of: #""id":"manual""#, with: #""id":"buy_usd""#).utf8))
            case "/v1/event/close":
                let json = try body(request)
                precondition(json["run_id"] as? String == "run-test")
                return (200, Data(#"{"run_id":"run-test","status":"closed"}"#.utf8))
            default: preconditionFailure("Endpoint inesperado: \(request.url!.path)")
            }
        }
        let mode = try await service.mode()
        precondition(mode == .live)
        let overview = try await service.overview()
        precondition(overview.equityUsd == nil && overview.cash.totalArs == nil)
        precondition(overview.openOrders.first?.orderId == "000123")
        precondition(overview.openOrders.first?.quantity == 1.5)
        let reviewed = try await service.proposeManual(input)
        precondition(reviewed.proposal.orders.first?.currency == "USD")
        precondition(reviewed.proposal.orders.first?.amount == 18.75)

        let before = StubProtocol.requests.count
        await mustFail { _ = try await service.executeProposal(reviewed, acknowledged: false) }
        let expired = ReviewedOperationProposal(reviewed.proposal, requestStartedAt: Date(timeIntervalSince1970: 0))
        await mustFail { _ = try await service.executeProposal(expired, acknowledged: true) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let redJSON = proposal.replacingOccurrences(of: #""checks":[]"#,
            with: #""checks":[{"level":"red","title":"Bloqueada","detail":"Sin puntas de hoy"}]"#)
        let red = ReviewedOperationProposal(try decoder.decode(OperationProposal.self, from: Data(redJSON.utf8)))
        await mustFail { _ = try await service.executeProposal(red, acknowledged: true) }
        precondition(StubProtocol.requests.count == before)

        // Execution and cancellation below reach only StubProtocol, never an external service.
        let result = try await service.executeProposal(reviewed, acknowledged: true)
        precondition(result.status == "executing")
        let cancellation = try await service.cancelOrder("000123")
        precondition(cancellation.orderId == "000123")
        let market = try await service.marketMovers(force: false)
        precondition(market.scanning && market.updatedAt == nil)
        _ = try await service.marketMovers(force: true)
        let radar = try await service.radar(force: false)
        precondition(radar.scanning && radar.mepRef == nil)
        _ = try await service.radar(force: true)
        let fx = try await service.proposeFX(.init(mode: .buyUsd, amountArs: 100, amountUsd: nil))
        precondition(fx.proposal.play.id == "buy_usd" && fx.proposal.allowsExecution)
        let closed = try await service.closeRun("run-test")
        precondition(closed.runId == "run-test")
        let invalidFXCount = StubProtocol.requests.count
        await mustFail { _ = try await service.proposeFX(.init(mode: .buyUsd, amountArs: nil, amountUsd: 100)) }
        precondition(StubProtocol.requests.count == invalidFXCount)

        let goodHandler = StubProtocol.handler!
        StubProtocol.handler = { _ in (200, Data(health.replacingOccurrences(of: "true", with: "false").utf8)) }
        let count = StubProtocol.requests.count
        await mustFail { _ = try await service.executeProposal(reviewed, acknowledged: true) }
        precondition(StubProtocol.requests.count == count + 1) // health only, no execution
        await mustFail { _ = try await service.cancelOrder("000123") }
        await mustFail { _ = try await service.closeRun("run-test") }

        StubProtocol.handler = { _ in (200, Data(#"{"status":"ok","mode":"mock","source":"mock","orders_enabled":true}"#.utf8)) }
        await mustFail { _ = try await service.mode() }
        let mockCount = StubProtocol.requests.count
        await mustFail { _ = try await service.proposeManual(input) }
        precondition(StubProtocol.requests.count == mockCount + 1)
        await mustFail { _ = try await service.marketMovers(force: false) }
        await mustFail { _ = try await service.radar(force: false) }
        await mustFail { _ = try await service.proposeFX(.init(mode: .buyUsd, amountArs: 100, amountUsd: nil)) }
        StubProtocol.handler = { _ in (200, Data(#"{"status":"ok","mode":"mcp_mock"}"#.utf8)) }
        do {
            _ = try await service.mode()
            preconditionFailure("No debe aceptar el backend anterior")
        } catch let error as BackendFailure {
            precondition(error.message.contains("conexión con Brújula necesita actualizarse"))
        }
        StubProtocol.handler = { request in
            if request.url!.path == "/health" { return try goodHandler(request) }
            return (403, Data(#"{"error":"Sin puntas de hoy: no parece el simulador"}"#.utf8))
        }
        do {
            _ = try await service.proposeManual(input)
            preconditionFailure("Debía devolver el bloqueo del servidor")
        } catch let error as BackendFailure {
            precondition(error.message == InvestorCopy.message("Sin puntas de hoy: no parece el simulador"))
        }
        let invalid = HackaiolBackendService(address: "http://example.com:8766", session: session)
        let invalidCount = StubProtocol.requests.count
        await mustFail { _ = try await invalid.mode() }
        precondition(StubProtocol.requests.count == invalidCount)
        for request in StubProtocol.requests {
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
            precondition(request.value(forHTTPHeaderField: "Origin") == nil)
            precondition(request.url?.host == "127.0.0.1")
        }
        if CommandLine.arguments.count > 1 {
            struct WireFixtures: Decodable {
                let health: SimulatorHealth
                let overview: SimulatorOverview
                let proposal: OperationProposal
                let movers: MarketSnapshot
                let radar: RadarSnapshot
                let fxProposal: OperationProposal
            }
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            let wire = try decoder.decode(WireFixtures.self, from: data)
            precondition(wire.health.mode == "mock" && !wire.health.usesOfficialAPI)
            precondition(!wire.overview.positions.isEmpty)
            precondition(wire.proposal.play.id == "manual" && !wire.proposal.orders.isEmpty)
            precondition(!wire.movers.rows.isEmpty && !wire.radar.rows.isEmpty)
            precondition(wire.fxProposal.play.id == "buy_usd" && wire.fxProposal.fx != nil)
        }
        try checkRetailAnalysis()
        print("Contrato iOS/backend OK: JSON, monedas, nulos, IDs y bloqueos. Sin conexiones externas.")
    }

    static func checkRetailAnalysis() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func order(_ edits: [String: Any] = [:]) throws -> SimulatorOrder {
            var json: [String: Any] = ["symbol": "TEST", "side": "buy", "status": "ok", "quantity": 10,
                                      "limit_price": 100, "amount": 1000, "amount_ars": 1000, "currency": "ARS"]
            json.merge(edits) { _, new in new }
            return try decoder.decode(SimulatorOrder.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let overview = try decoder.decode(SimulatorOverview.self, from: Data(#"{"mode":"sim","orders_enabled":true,"equity_now_ars":10000,"cash":{"t0":5000,"usd":100},"positions":[{"symbol":"TEST","value_ars":2000}],"open_orders":[],"protections":[],"runs":[],"updated_at":"test"}"#.utf8))
        func near(_ value: Double?, _ expected: Double) {
            precondition(value != nil && abs(value! - expected) < 0.000001)
        }
        let review = RetailOrderAnalysis(order: try order(), referenceRoundTripPct: 1.5, overview: overview)
        near(review.entryCost, 7.5)
        near(review.estimatedDebit, 1007.5)
        near(review.remainingCash, 3992.5)
        near(review.cashUsePct, 20.15)
        near(review.portfolioSharePct, 30)
        near(review.scenarios.first?.grossResult, -30)
        near(review.scenarios.first?.netResult, -44.775)
        near(review.scenarios[1].netResult, -15) // Flat price still loses both commissions.
        near(review.scenarios.last?.netResult, 34.625)
        near(review.breakEvenRisePct, 1.51133501259446)

        let dollar = RetailOrderAnalysis(order: try order(["currency":"USD", "amount":50, "amount_ars":60000]), referenceRoundTripPct: 1.5, overview: overview)
        near(dollar.estimatedDebit, 50.375)
        near(dollar.remainingCash, 49.625) // Uses USD cash, never ARS.
        let noConversion = RetailOrderAnalysis(order: try order(["currency":"USD", "amount_ars":NSNull()]), referenceRoundTripPct: nil, overview: overview)
        precondition(noConversion.portfolioSharePct == nil)
        precondition(noConversion.entryCost == nil && noConversion.estimatedDebit == nil)
        precondition(noConversion.scenarios.allSatisfy { $0.netResult == nil })
        for edits in [["amount":NSNull()], ["amount":-1], ["currency":NSNull()], ["currency":"EUR"]] as [[String: Any]] {
            let invalid = RetailOrderAnalysis(order: try order(edits), referenceRoundTripPct: 1.5, overview: overview)
            precondition(invalid.scenarios.isEmpty && invalid.estimatedDebit == nil)
        }
        // Bond quotes per 100 units must use the supplied amount, never price × quantity.
        let bond = RetailOrderAnalysis(order: try order(["quantity":100, "limit_price":60000, "amount":60000]), referenceRoundTripPct: 1.5, overview: nil)
        near(bond.grossAmount, 60000)
        precondition(bond.remainingCash == nil && bond.portfolioSharePct == nil)
        let noFees = RetailOrderAnalysis(order: try order(), referenceRoundTripPct: 0, overview: nil)
        near(noFees.estimatedDebit, 1000)
        near(noFees.scenarios.last?.netResult, 50)
        let invalidFee = RetailOrderAnalysis(order: try order(), referenceRoundTripPct: -1, overview: nil)
        precondition(invalidFee.entryCost == nil)
        precondition(InvestorCopy.message("Capital insuficiente") == "Capital insuficiente")
        precondition(!InvestorCopy.message("Error de API del backend").lowercased().contains("backend"))
        precondition(InvestorCopy.message("Sin puntas de hoy: no parece el simulador").contains("seguridad"))
        print("Análisis minorista OK: costos, escenarios, monedas, saldo, exposición y datos incompletos.")
    }

}
