package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.EquityAiProvider
import com.mtirao.personalfinancial.core.model.EquityIndicators
import com.mtirao.personalfinancial.core.model.EquityInsight
import com.mtirao.personalfinancial.core.model.EquitySignal
import com.mtirao.personalfinancial.core.model.Preferences
import com.mtirao.personalfinancial.core.model.numericEquals
import com.mtirao.personalfinancial.core.model.sharesLabel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.util.Locale

class EquityModelsTests {
    @Test
    fun preferencesEquityAiProviderMapping() {
        assertEquals(EquityAiProvider.ANTHROPIC, EquityAiProvider.fromWire(null))
        assertEquals(EquityAiProvider.GEMINI, EquityAiProvider.fromWire("gemini"))
        assertEquals(EquityAiProvider.ANTIGRAVITY, EquityAiProvider.fromWire("ANTIGRAVITY"))
        assertEquals(EquityAiProvider.ANTHROPIC, EquityAiProvider.fromWire("unknown"))

        val defaultPrefs = Preferences(baseCurrency = "EUR", equityAiProvider = EquityAiProvider.GEMINI)
        assertNull(defaultPrefs.equityAiModel)
        assertEquals("gemini-4-hydrogen", defaultPrefs.effectiveAiModel)

        val customPrefs = Preferences(
            baseCurrency = "USD",
            equityAiProvider = EquityAiProvider.GEMINI,
            equityAiModel = "gemini-4-neon",
        )
        assertEquals("gemini-4-neon", customPrefs.effectiveAiModel)
    }

    @Test
    fun roundedCloseAndSharesLabel() {
        val insight = EquityInsight(
            ticker = "AAPL",
            signal = EquitySignal.BUY,
            score = 3,
            emoji = "📈",
            reasons = listOf("RSI neutral"),
            aiSummary = "Strong momentum",
            aiNote = null,
            indicators = EquityIndicators(
                close = BigDecimal("189.456"),
                volume = 54_000_000.0,
                rsi = 52.3,
                macdHistogram = 0.1234,
                macdLine = 1.2,
                macdSignal = 1.07,
                bbUpper = BigDecimal("195.0"),
                bbLower = BigDecimal("175.0"),
                bbPctB = 0.72,
                sma50 = BigDecimal("182.0"),
                sma200 = BigDecimal("170.0"),
                volumeAvg20d = 48_000_000.0,
                volumeSpike = false,
            ),
        )
        assertTrue(insight.roundedClose.numericEquals(BigDecimal("189.46")))
        assertEquals("1 share", BigDecimal("1").sharesLabel(Locale.US))
        assertEquals("2.5 shares", BigDecimal("2.5").sharesLabel(Locale.US))
    }
}
