package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.AllocationTarget
import com.mtirao.personalfinancial.core.model.AssessmentDraft
import com.mtirao.personalfinancial.core.model.Asset
import com.mtirao.personalfinancial.core.model.AssetCategory
import com.mtirao.personalfinancial.core.model.AssetKind
import com.mtirao.personalfinancial.core.model.CreateAssetDraft
import com.mtirao.personalfinancial.core.model.ExperienceLevel
import com.mtirao.personalfinancial.core.model.FinancialCapacity
import com.mtirao.personalfinancial.core.model.FxInfo
import com.mtirao.personalfinancial.core.model.InvestorProfile
import com.mtirao.personalfinancial.core.model.InvestorProfilePolicy
import com.mtirao.personalfinancial.core.model.InvestorProfileStanding
import com.mtirao.personalfinancial.core.model.MarketDropReaction
import com.mtirao.personalfinancial.core.model.NetWorthPoint
import com.mtirao.personalfinancial.core.model.NetWorthRange
import com.mtirao.personalfinancial.core.model.NetWorthSummary
import com.mtirao.personalfinancial.core.model.ProfileDraft
import com.mtirao.personalfinancial.core.model.RiskTier
import com.mtirao.personalfinancial.core.model.RiskTolerance
import com.mtirao.personalfinancial.core.model.numericEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.time.Instant
import java.time.LocalDate
import java.util.Locale

class FeatureTests {
    @Test
    fun netWorthSliceCarriesPriorPointToCutoff() {
        val summary = NetWorthSummary(
            currency = "USD",
            asOf = "2026-12-15",
            totalAssets = BigDecimal("1000"),
            totalLiabilities = BigDecimal("200"),
            netWorth = BigDecimal("800"),
            assetCount = 1,
            liabilityCount = 1,
            byCategory = emptyList(),
            history = listOf(
                NetWorthPoint("2026-01-01", BigDecimal("500"), BigDecimal("200"), BigDecimal.ZERO, BigDecimal("300")),
                NetWorthPoint("2026-08-01", BigDecimal("700"), BigDecimal("200"), BigDecimal.ZERO, BigDecimal("500")),
                NetWorthPoint("2026-11-01", BigDecimal("1000"), BigDecimal("200"), BigDecimal.ZERO, BigDecimal("800")),
            ),
            missingRates = emptyList(),
            fx = FxInfo("2026-12-15", "sample"),
        )

        val sliced = summary.sliceHistory(NetWorthRange.THREE_MONTHS, today = LocalDate.of(2026, 12, 15))
        assertEquals(2, sliced.size)
        assertEquals("2026-09-15", sliced[0].date)
        assertTrue(sliced[0].netWorth.numericEquals(BigDecimal("500")))
        assertEquals("2026-11-01", sliced[1].date)
    }

    @Test
    fun investorProfilePolicyStandingTransitions() {
        val now = Instant.parse("2026-12-15T00:00:00Z")
        fun profileWith(reviewDueAt: String, reviewRequired: Boolean = false) = InvestorProfile(
            capacity = FinancialCapacity(10, 6, BigDecimal("10000"), BigDecimal("500"), "USD"),
            tolerance = RiskTolerance(ExperienceLevel.INTERMEDIATE, 20, MarketDropReaction.HOLD, false),
            capacityScore = 70,
            toleranceScore = 60,
            riskScore = 60,
            riskTier = RiskTier.GROWTH,
            targetAllocation = AllocationTarget(70, 20, 5, 5),
            createdAt = "2025-12-15T00:00:00Z",
            updatedAt = "2025-12-15T00:00:00Z",
            reviewDueAt = reviewDueAt,
            reviewRequired = reviewRequired,
        )

        assertEquals(InvestorProfileStanding.MISSING, InvestorProfilePolicy.standing(null, now = now))
        assertEquals(InvestorProfileStanding.EXPIRED, InvestorProfilePolicy.standing(profileWith("2026-12-01T00:00:00Z"), now = now))
        assertEquals(InvestorProfileStanding.DUE_SOON, InvestorProfilePolicy.standing(profileWith("2027-01-05T00:00:00Z"), now = now))
        assertEquals(InvestorProfileStanding.CURRENT, InvestorProfilePolicy.standing(profileWith("2027-06-01T00:00:00Z"), now = now))
    }

    @Test
    fun assessmentAndAssetAndProfileDraftValidation() {
        val assessment = AssessmentDraft(
            timeHorizonText = "10",
            emergencyFundText = "6",
            investableAmountText = "5000",
            monthlyContributionText = "200",
            currency = "USD",
            experienceLevel = ExperienceLevel.INTERMEDIATE,
            maxAcceptableLossText = "25",
            marketDropReaction = MarketDropReaction.HOLD,
            esgPreference = true,
        ).validate(Locale.US)
        assertTrue(assessment.isSuccess)

        val asset = CreateAssetDraft(
            kind = AssetKind.ASSET,
            name = "AAPL",
            category = AssetCategory.EQUITY,
            currency = "USD",
            quantityText = "10.5",
            valueText = "200",
            valuedAt = LocalDate.of(2026, 12, 15),
        ).validate(today = LocalDate.of(2026, 12, 15), locale = Locale.US)
        assertTrue(asset.isSuccess)
        assertTrue(asset.getOrThrow().quantity!!.numericEquals(BigDecimal("10.5")))

        val profile = ProfileDraft(
            firstname = "Grace",
            lastname = "Hopper",
            email = "grace@example.com",
            cellphone = "+1 (555) 123-4567",
        ).validate()
        assertTrue(profile.isSuccess)

        val holding = Asset(
            id = "a1",
            kind = AssetKind.ASSET,
            name = "AAPL",
            category = AssetCategory.EQUITY,
            currency = "USD",
            quantity = BigDecimal("3"),
            currentValue = BigDecimal("100.50"),
            currentValueDate = "2026-12-15",
            previousValue = BigDecimal("95.00"),
            createdAt = "2026-12-01T00:00:00Z",
            updatedAt = "2026-12-15T00:00:00Z",
        )
        assertTrue(holding.totalCurrentValue.numericEquals(BigDecimal("301.50")))
        assertTrue(holding.totalPreviousValue!!.numericEquals(BigDecimal("285.00")))
    }
}
