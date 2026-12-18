package com.mtirao.personalfinancial.core.model

import java.math.BigDecimal

/** Technical analysis signal returned by `GET /equities/analyze/{ticker}`. */
enum class EquitySignal(val rawValue: String) {
    BUY("BUY"),
    HOLD("HOLD"),
    SELL("SELL"),
    ;

    val label: String get() = rawValue

    companion object {
        fun fromRawValue(raw: String): EquitySignal =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) } ?: HOLD
    }
}

data class EquityIndicators(
    val close: BigDecimal,
    val volume: Double,
    val rsi: Double?,
    val macdHistogram: Double?,
    val macdLine: Double?,
    val macdSignal: Double?,
    val bbUpper: BigDecimal?,
    val bbLower: BigDecimal?,
    val bbPctB: Double?,
    val sma50: BigDecimal?,
    val sma200: BigDecimal?,
    val volumeAvg20d: Double?,
    val volumeSpike: Boolean,
)

data class EquityInsight(
    val ticker: String,
    val signal: EquitySignal,
    val score: Int,
    val emoji: String,
    val reasons: List<String>,
    val aiSummary: String?,
    val aiNote: String?,
    val indicators: EquityIndicators,
) {
    val id: String get() = ticker

    /** Latest market close rounded to 2 decimal places for display and valuation storage. */
    val roundedClose: BigDecimal
        get() = indicators.close.roundedToCurrency()
}
