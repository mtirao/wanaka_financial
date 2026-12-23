package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.PricingUnit
import com.mtirao.personalfinancial.core.model.Product
import com.mtirao.personalfinancial.core.model.SharedShoppingLinkParser
import com.mtirao.personalfinancial.core.model.ShoppingPricing
import com.mtirao.personalfinancial.core.model.numericEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.util.Locale

class ShoppingTests {
    @Test
    fun pricingAndProductSubtitle() {
        assertTrue(ShoppingPricing.totalPrice(BigDecimal("1.5"), BigDecimal("2.33")).numericEquals(BigDecimal("3.50")))
        assertTrue(ShoppingPricing.unitPrice(BigDecimal("3"), BigDecimal("10"))!!.numericEquals(BigDecimal("3.3333")))
        assertNull(ShoppingPricing.unitPrice(BigDecimal.ZERO, BigDecimal("10")))
        assertEquals("2.5 kg", ShoppingPricing.formatQuantity(BigDecimal("2.5"), PricingUnit.KG, Locale.US))

        val p = Product(
            id = "p1",
            name = "Olive Oil",
            brand = "Carbonell",
            presentation = "1L",
            defaultUnit = PricingUnit.UNIT,
            createdAt = "2026-12-01T00:00:00Z",
            updatedAt = "2026-12-01T00:00:00Z",
        )
        assertEquals("Carbonell · 1L", p.subtitle)
    }

    @Test
    fun sharedLinkParserExtractsTokenFromAppLinkAndCustomScheme() {
        val token = "AbCdEfGhIjKlMnOpQrStUvWxYz012345"
        assertEquals(token, SharedShoppingLinkParser.extractToken("https://finance.wanaka.com.ar/shared/shopping/$token"))
        assertEquals(token, SharedShoppingLinkParser.extractToken("http://localhost:4000/shared/shopping/$token"))
        assertEquals(token, SharedShoppingLinkParser.extractToken("wanaka://shared/shopping/$token"))
        assertNull(SharedShoppingLinkParser.extractToken("https://finance.wanaka.com.ar/shopping/$token"))
        assertNull(SharedShoppingLinkParser.extractToken("wanaka://shared/shopping/too-short"))
    }
}
