package com.mtirao.personalfinancial

import com.mtirao.personalfinancial.data.AppPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
}
