import XCTest

@MainActor
final class EvaUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
    }

    private func launch(reset: Bool = true, largeType: Bool = false, proposal: String? = nil) {
        app = XCUIApplication()
        // Empty provider and separate preferences. UI tests cannot contact the backend or trade.
        app.launchEnvironment["IOL_UI_TESTING"] = "1"
        if let proposal { app.launchEnvironment["IOL_UI_TEST_PROPOSAL"] = proposal }
        if largeType { app.launchEnvironment["IOL_UI_TEST_LARGE_TYPE"] = "1" }
        if reset { app.launchArguments.append("--reset-eva-test-preferences") }
        app.launch()
        XCTAssertTrue(app.buttons["theme.toggle"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["SIN DATOS DE CUENTA"].waitForExistence(timeout: 5), "UI tests must use the empty provider")
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func tapTab(_ identifier: String) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
        button.tap()
    }

    private func closeSheet() {
        let close = app.buttons["sheet.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
    }

    func testAppearanceSwitchPersistsAcrossLaunches() {
        launch()
        XCTAssertEqual(app.buttons["theme.toggle"].label, "Activar modo oscuro")
        capture("01-Home-Light")
        app.buttons["theme.toggle"].tap()
        XCTAssertEqual(app.buttons["theme.toggle"].label, "Activar modo claro")
        capture("02-Home-Dark")
        app.terminate()
        launch(reset: false)
        XCTAssertEqual(app.buttons["theme.toggle"].label, "Activar modo claro")
    }

    func testAllPrimaryDestinationsAndEmptyOrderForm() {
        launch()
        tapTab("tab.waveform.path.ecg")
        XCTAssertTrue(app.textFields["market.search"].waitForExistence(timeout: 5))
        capture("03-Market-Light")
        tapTab("tab.chart.pie")
        XCTAssertTrue(app.staticTexts["Tu cartera"].waitForExistence(timeout: 5))
        tapTab("tab.wallet.bifold")
        XCTAssertTrue(app.staticTexts["Tu dinero"].waitForExistence(timeout: 5))
        tapTab("tab.copilot")
        let symbol = app.textFields["manual.symbol"]
        XCTAssertTrue(symbol.waitForExistence(timeout: 5))
        let initialSymbol = symbol.value as? String
        XCTAssertTrue(initialSymbol == nil || initialSymbol == "" || initialSymbol == symbol.placeholderValue)
        XCTAssertFalse(app.buttons["manual.review"].isEnabled)
        capture("04-Manual-Order-Light")
        closeSheet()
        tapTab("tab.house")
        XCTAssertTrue(app.staticTexts["Vista general"].waitForExistence(timeout: 5))
    }

    func testWalletCurrencyAndSettlementExpansion() {
        launch()
        tapTab("tab.wallet.bifold")
        app.buttons["wallet.currency.USD"].tap()
        XCTAssertTrue(app.staticTexts["Tu saldo en dólares"].exists)
        app.buttons["wallet.currency.ARS"].tap()
        let terms = app.buttons["wallet.terms"]
        XCTAssertTrue(terms.isHittable)
        terms.tap()
        XCTAssertTrue(app.descendants(matching: .any)["wallet.term.T0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["wallet.term.T1"].exists)
        capture("05-Wallet-Expanded")
        app.buttons["header.help"].tap()
        XCTAssertTrue(app.staticTexts["Sobre mi dinero"].waitForExistence(timeout: 5))
        closeSheet()
    }

    func testHelpAndProfileSheetsUseCurrentTheme() {
        launch()
        app.buttons["theme.toggle"].tap()
        app.buttons["header.help"].tap()
        XCTAssertTrue(app.staticTexts["Ayuda"].waitForExistence(timeout: 5))
        capture("06-Help-Dark")
        closeSheet()
        app.buttons["header.profile"].tap()
        XCTAssertTrue(app.staticTexts["Perfil no disponible"].waitForExistence(timeout: 5))
        closeSheet()
    }

    func testUnavailablePlanningCannotSubmit() {
        launch()
        tapTab("tab.copilot")
        app.segmentedControls.buttons["Aporte mensual"].tap()
        let calculate = app.buttons["Calcular simulación"]
        XCTAssertTrue(calculate.waitForExistence(timeout: 5))
        XCTAssertFalse(calculate.isEnabled)
        app.segmentedControls.buttons["Plata quieta"].tap()
        XCTAssertFalse(calculate.isEnabled)
        closeSheet()
    }

    func testRadarOpensWithNoInventedQuoteOrEnabledScan() {
        launch()
        tapTab("tab.waveform.path.ecg")
        let product = app.buttons["product.mep"]
        for _ in 0..<10 {
            if product.exists && product.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(product.isHittable)
        product.tap()
        XCTAssertTrue(app.staticTexts["Radar de dólar"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["radar.scan"].isEnabled)
        capture("07-Radar-Empty")
        closeSheet()
    }

    func testVisibilityControlAndLargeTextInBothThemes() {
        launch(largeType: true)
        XCTAssertGreaterThan(app.staticTexts["Vista general"].frame.height, 45)
        XCTAssertTrue(app.buttons["theme.toggle"].isHittable)
        let visibility = app.buttons["balance.visibility"].firstMatch
        XCTAssertTrue(visibility.isHittable)
        let original = visibility.label
        visibility.tap()
        XCTAssertNotEqual(visibility.label, original)
        capture("08-Large-Type-Light")
        app.buttons["theme.toggle"].tap()
        capture("09-Large-Type-Dark")
        tapTab("tab.wallet.bifold")
        XCTAssertTrue(app.buttons["wallet.currency.USD"].isHittable)
        tapTab("tab.chart.pie")
        XCTAssertTrue(app.staticTexts["Tu cartera"].exists)
    }

    private var retailProposal: String {
        #"{"proposal_id":"ui-only","expires_in_s":600,"play":{"id":"manual","title":"Revisar compra TEST"},"orders":[{"symbol":"TEST","side":"buy","status":"ok","quantity":10,"limit_price":100,"amount":1000,"amount_ars":1000,"currency":"ARS","settlement_term":"T0","day_change_pct":2}],"checks":[],"warning":"Orden manual: pasa por los mismos controles que las jugadas.","breakeven_pct":1.5,"can_execute":true}"#
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<25 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTFail("Element never became reachable: \(element)")
    }

    func testRetailPurchaseReviewExplainsCostsAndRisks() {
        launch(proposal: retailProposal)
        tapTab("tab.copilot")
        let impact = app.staticTexts["Cómo impacta en tu dinero"]
        XCTAssertTrue(impact.waitForExistence(timeout: 5))
        reveal(app.staticTexts["Total estimado a debitar"])
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "1.007,50")).firstMatch.exists)
        capture("10-Retail-Purchase-Costs")
        reveal(app.staticTexts["Si el precio sube o baja"])
        reveal(app.staticTexts["SI BAJA 3%"])
        XCTAssertTrue(app.staticTexts["SI BAJA 3%"].isHittable)
        app.swipeUp()
        capture("11-Retail-Purchase-Scenarios")
        reveal(app.staticTexts["Cómo se intenta cuidar tu compra"])
        capture("12-Retail-Purchase-Protections")
        reveal(app.descendants(matching: .any)["order.acknowledgement"].firstMatch)
        XCTAssertFalse(app.buttons["manual.execute"].isEnabled)
        app.descendants(matching: .any)["order.acknowledgement"].firstMatch.tap()
        // The isolated account is read-only; even an acknowledged fixture cannot trade.
        reveal(app.buttons["manual.execute"])
        XCTAssertFalse(app.buttons["manual.execute"].isEnabled)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "backend")).firstMatch.exists)
    }

    func testRetailPurchaseReviewHonorsPrivacyWithLargeTextAndDarkTheme() {
        launch(largeType: true, proposal: retailProposal)
        app.buttons["balance.visibility"].firstMatch.tap()
        app.buttons["theme.toggle"].tap()
        tapTab("tab.copilot")
        XCTAssertTrue(app.staticTexts["Cómo impacta en tu dinero"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(app.staticTexts["Revisá qué estás por operar, cuánto dinero necesitás y qué riesgos asumís antes de confirmar."].frame.height, 60)
        reveal(app.staticTexts["Total estimado a debitar"])
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "1.007,50")).firstMatch.exists)
        capture("13-Retail-Purchase-Large-Dark")
        reveal(app.descendants(matching: .any)["order.acknowledgement"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["order.acknowledgement"].firstMatch.isHittable)
    }

    func testExpiredRetailReviewCannotSubmit() {
        launch(proposal: retailProposal.replacingOccurrences(of: "\"expires_in_s\":600", with: "\"expires_in_s\":0"))
        tapTab("tab.copilot")
        XCTAssertTrue(app.staticTexts["Cómo impacta en tu dinero"].waitForExistence(timeout: 5))
        reveal(app.descendants(matching: .any)["order.acknowledgement"].firstMatch)
        app.descendants(matching: .any)["order.acknowledgement"].firstMatch.tap()
        reveal(app.buttons["manual.execute"])
        XCTAssertFalse(app.buttons["manual.execute"].isEnabled)
        XCTAssertTrue(app.staticTexts["Esta revisión venció. Volvé a revisar para ver precios actualizados."].exists)
        XCTAssertTrue(app.buttons["order.refresh"].exists)
    }

}
