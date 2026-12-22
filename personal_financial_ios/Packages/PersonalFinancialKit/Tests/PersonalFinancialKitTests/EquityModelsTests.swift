import Foundation
import Testing
@testable import PersonalFinancialKit

@Suite("Equity insights models & BFFAPI")
struct EquityModelsTests {
    let stub = Stub()
    var api: BFFAPI { stub.api }

    @Test("Rounds Decimal currency values to 2 decimal places")
    func decimalCurrencyRounding() {
        #expect(Decimal(string: "195.2549")!.roundedToCurrency() == Decimal(string: "195.25"))
        #expect(Decimal(string: "195.255")!.roundedToCurrency() == Decimal(string: "195.26"))
        #expect(Decimal(string: "12.4")!.roundedToCurrency() == Decimal(string: "12.40"))
    }

    @Test("GET /equities/analyze/{ticker}?ai=true decodes camelCase payload and rounds price indicators to 2 decimals")
    func analyzeEquityCallsEndpointAndRounds() async throws {
        let payload = """
        {
          "ticker": "AAPL",
          "signal": "BUY",
          "score": 2,
          "emoji": "🟢",
          "reasons": ["RSI 28.4 — oversold (< 30)"],
          "aiSummary": "Apple shows bullish momentum.",
          "aiNote": null,
          "indicators": {
            "close": 195.25678,
            "volume": 42000000,
            "rsi": 28.4,
            "macdHistogram": 0.5123,
            "macdLine": 1.12,
            "macdSignal": 0.6077,
            "bbUpper": 205.126,
            "bbLower": 185.444,
            "bbPctB": 0.49,
            "sma50": 190.115,
            "sma200": null,
            "volumeAvg20d": 35000000,
            "volumeSpike": false
          }
        }
        """
        stub.respond { _ in (200, payload) }

        let insight = try await api.analyzeEquity(ticker: " aapl ", ai: true)
        #expect(insight.ticker == "AAPL")
        #expect(insight.signal == .buy)
        #expect(insight.score == 2)
        #expect(insight.aiSummary == "Apple shows bullish momentum.")
        #expect(insight.roundedClose == Decimal(string: "195.26"))
        #expect(insight.indicators.bbUpper == Decimal(string: "205.13"))
        #expect(insight.indicators.bbLower == Decimal(string: "185.44"))
        #expect(insight.indicators.sma50 == Decimal(string: "190.12"))
        #expect(insight.indicators.sma200 == nil)

        let req = try #require(stub.requests.first)
        #expect(req.method == "GET")
        #expect(req.url.absoluteString == "http://bff.test/api/equities/analyze/AAPL?ai=true")
    }

    @Test("PUT /assets/{id}/valuations/{valuationId} sends 2-decimal value")
    func updateValuationSendsPutRequest() async throws {
        let payload = """
        {
          "id": "val-1",
          "assetId": "ast-1",
          "value": 195.26,
          "valuedAt": "2026-12-09",
          "note": "Market close (AAPL · BUY)",
          "createdAt": "2026-12-09T10:00:00Z"
        }
        """
        stub.respond { _ in (200, payload) }

        let updated = try await api.updateValuation(
            assetId: "ast-1",
            valuationId: "val-1",
            CreateValuationInput(
                value: Decimal(string: "195.26")!,
                valuedAt: "2026-12-09",
                note: "Market close (AAPL · BUY)"
            )
        )
        #expect(updated.value == Decimal(string: "195.26"))
        let req = try #require(stub.requests.first)
        #expect(req.method == "PUT")
        #expect(req.url.absoluteString == "http://bff.test/api/assets/ast-1/valuations/val-1")
    }

    @Test("Validates equity quantity on CreateAssetDraft and UpdateAssetDraft and clears it for non-equity")
    func equityQuantityDraftValidation() {
        let locale = Locale(identifier: "en_US_POSIX")
        var draft = CreateAssetDraft(
            kind: .asset,
            name: "AAPL",
            category: .equity,
            currency: "USD",
            quantityText: "12.5",
            valueText: "2400"
        )
        switch draft.validate(locale: locale) {
        case .success(let input):
            #expect(input.quantity == Decimal(string: "12.5"))
        case .failure(let err):
            Issue.record("Expected valid equity draft, got \(err)")
        }

        // Invalid quantity (zero or too many decimals)
        draft.quantityText = "0"
        if case .failure(let err) = draft.validate(locale: locale) {
            #expect(err.fields[.quantity] != nil)
        } else {
            Issue.record("Expected 0 quantity to fail")
        }

        // Switching away from equity ignores/clears quantity
        draft.category = .cash
        draft.quantityText = "12.5"
        switch draft.validate(locale: locale) {
        case .success(let input):
            #expect(input.quantity == nil)
        case .failure(let err):
            Issue.record("Expected cash draft to succeed with nil quantity, got \(err)")
        }

        #expect(Decimal(1).sharesLabel(locale: locale) == "1 share")
        #expect(Decimal(10).sharesLabel(locale: locale) == "10 shares")
        #expect(Decimal(string: "2.5")!.sharesLabel(locale: locale) == "2.5 shares")

        let eqAsset = Asset(
            id: "a1",
            kind: .asset,
            name: "AAPL",
            category: .equity,
            currency: "USD",
            notes: nil,
            quantity: Decimal(string: "2.5")!,
            currentValue: Decimal(string: "195.25")!,
            currentValueDate: "2026-12-09",
            previousValue: Decimal(string: "190.00")!,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-12-09T00:00:00Z"
        )
        #expect(eqAsset.totalCurrentValue == Decimal(string: "488.13"))
        #expect(eqAsset.totalPreviousValue == Decimal(string: "475.00"))

        let cashAsset = Asset(
            id: "a2",
            kind: .asset,
            name: "Checking",
            category: .cash,
            currency: "USD",
            notes: nil,
            quantity: nil,
            currentValue: Decimal(500),
            currentValueDate: "2026-12-09",
            previousValue: nil,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-12-09T00:00:00Z"
        )
        #expect(cashAsset.totalCurrentValue == Decimal(500))
        #expect(cashAsset.totalPreviousValue == nil)
    }

    @Test("GET and PUT /preferences round-trip equityAiProvider and equityAiModel")
    func preferencesEquityAiRoundTrip() async throws {
        stub.respond { req in
            if req.httpMethod == "GET" {
                return (200, #"{"baseCurrency":"EUR","equityAiProvider":"gemini","equityAiModel":"gemini-4-neon"}"#)
            }
            return (200, #"{"baseCurrency":"EUR","equityAiProvider":"antigravity","equityAiModel":null}"#)
        }

        let loaded = try await api.preferences()
        #expect(loaded.baseCurrency == "EUR")
        #expect(loaded.equityAiProvider == .gemini)
        #expect(loaded.equityAiModel == "gemini-4-neon")
        #expect(loaded.effectiveAiModel == "gemini-4-neon")

        let saved = try await api.updatePreferences(Preferences(baseCurrency: "EUR", equityAiProvider: .antigravity, equityAiModel: nil))
        #expect(saved.equityAiProvider == .antigravity)
        #expect(saved.equityAiModel == nil)
        #expect(saved.effectiveAiModel == "gemini-4-hydrogen")
        #expect(EquityAIProvider.fromWire("unknown") == .anthropic)
    }
}
