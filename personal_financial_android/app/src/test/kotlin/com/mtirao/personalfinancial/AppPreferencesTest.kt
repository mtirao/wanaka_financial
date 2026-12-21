package com.mtirao.personalfinancial

import com.mtirao.personalfinancial.data.AppPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppPreferencesTest {
    @Test
    fun normalizesServerUrlsLikeIos() {
        assertEquals("http://localhost:4000/api", AppPreferences.normalizeServerUrl("localhost:4000"))
        assertEquals("http://10.0.2.2:4000/api", AppPreferences.normalizeServerUrl("http://10.0.2.2:4000"))
        assertEquals("https://finance.example.com/api", AppPreferences.normalizeServerUrl("https://finance.example.com/api/"))
        assertNull(AppPreferences.normalizeServerUrl("   "))
        assertNull(AppPreferences.normalizeServerUrl("ftp://example.com"))
    }

    @Test
    fun resolvesEffectiveServerUrlByBuildType() {
        val prod = "https://finance.wanaka.com.ar/api"
        val dev = "http://10.0.2.2:4000/api"
        val override = "http://192.168.1.50:4000/api"

        // Debug builds honor stored override or fall back to default
        assertEquals(override, AppPreferences.resolveEffectiveServerUrl(override, dev, isDebug = true))
        assertEquals(dev, AppPreferences.resolveEffectiveServerUrl(null, dev, isDebug = true))
        assertEquals(dev, AppPreferences.resolveEffectiveServerUrl("   ", dev, isDebug = true))

        // Release builds always enforce the compiled production URL
        assertEquals(prod, AppPreferences.resolveEffectiveServerUrl(override, prod, isDebug = false))
        assertEquals(prod, AppPreferences.resolveEffectiveServerUrl(null, prod, isDebug = false))
    }

    @Test
    fun buildConfigDefaultServerUrlMatchesBuildType() {
        if (BuildConfig.DEBUG) {
            assertEquals("http://10.0.2.2:4000/api", BuildConfig.DEFAULT_SERVER_URL)
        } else {
            assertTrue(BuildConfig.DEFAULT_SERVER_URL.startsWith("https://"))
            assertEquals("https://finance.wanaka.com.ar/api", BuildConfig.DEFAULT_SERVER_URL)
        }
    }
}
