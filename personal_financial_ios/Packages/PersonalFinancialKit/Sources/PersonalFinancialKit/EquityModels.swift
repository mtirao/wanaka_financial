import Foundation

/// Technical analysis signal returned by `GET /equities/analyze/{ticker}`.
public enum EquitySignal: String, Codable, CaseIterable, Hashable, Sendable {
    case buy = "BUY"
    case hold = "HOLD"
    case sell = "SELL"

    public var label: String { rawValue }
}

/// Snapshot of technical indicators computed for a single equity ticker.
public struct EquityIndicators: Equatable, Hashable, Sendable {
    public let close: Decimal
    public let volume: Double
    public let rsi: Double?
    public let macdHistogram: Double?
    public let macdLine: Double?
    public let macdSignal: Double?
    public let bbUpper: Decimal?
    public let bbLower: Decimal?
    public let bbPctB: Double?
    public let sma50: Decimal?
    public let sma200: Decimal?
    public let volumeAvg20d: Double?
    public let volumeSpike: Bool

    public init(
        close: Decimal,
        volume: Double,
        rsi: Double?,
        macdHistogram: Double?,
        macdLine: Double?,
        macdSignal: Double?,
        bbUpper: Decimal?,
        bbLower: Decimal?,
        bbPctB: Double?,
        sma50: Decimal?,
        sma200: Decimal?,
        volumeAvg20d: Double?,
        volumeSpike: Bool
    ) {
        self.close = close
        self.volume = volume
        self.rsi = rsi
        self.macdHistogram = macdHistogram
        self.macdLine = macdLine
        self.macdSignal = macdSignal
        self.bbUpper = bbUpper
        self.bbLower = bbLower
        self.bbPctB = bbPctB
        self.sma50 = sma50
        self.sma200 = sma200
        self.volumeAvg20d = volumeAvg20d
        self.volumeSpike = volumeSpike
    }
}

/// Full technical + optional AI analysis for a single equity ticker.
public struct EquityInsight: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { ticker }

    public let ticker: String
    public let signal: EquitySignal
    public let score: Int
    public let emoji: String
    public let reasons: [String]
    public let aiSummary: String?
    public let aiNote: String?
    public let indicators: EquityIndicators

    /// Latest market close rounded to 2 decimal places for display and valuation storage.
    public var roundedClose: Decimal {
        indicators.close.roundedToCurrency()
    }

    public init(
        ticker: String,
        signal: EquitySignal,
        score: Int,
        emoji: String,
        reasons: [String],
        aiSummary: String?,
        aiNote: String?,
        indicators: EquityIndicators
    ) {
        self.ticker = ticker
        self.signal = signal
        self.score = score
        self.emoji = emoji
        self.reasons = reasons
        self.aiSummary = aiSummary
        self.aiNote = aiNote
        self.indicators = indicators
    }
}

public extension Decimal {
    /// Rounds to 2 decimal places using standard half-up (`plain`) rounding so currency values
    /// match Postgres `numeric(20, 2)` storage and UI currency formatting.
    func roundedToCurrency(scale: Int = 2) -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, scale, .plain)
        return result
    }
}
