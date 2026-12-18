package com.mtirao.personalfinancial.core

import com.mtirao.personalfinancial.core.model.EquitySignal
import com.mtirao.personalfinancial.core.model.ExpenseCategory
import com.mtirao.personalfinancial.core.model.ExpenseInput
import com.mtirao.personalfinancial.core.model.LoginCredentials
import com.mtirao.personalfinancial.core.model.RegisterInput
import com.mtirao.personalfinancial.core.model.RegistrationMode
import com.mtirao.personalfinancial.core.model.numericEquals
import com.mtirao.personalfinancial.core.network.ApiError
import com.mtirao.personalfinancial.core.network.BffApi
import com.mtirao.personalfinancial.core.network.WanakaApiClient
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.math.BigDecimal

class BffApiTests {
    private lateinit var server: MockWebServer
    private lateinit var api: BffApi

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
        api = BffApi(WanakaApiClient(server.url("/api").toString()))
    }

    @After
    fun tearDown() {
        server.shutdown()
    }

    @Test
    fun loginAndFriendly401Message() = runTest {
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"user":{"id":"u1","username":"ada@example.com","emailVerified":true}}""")
        )
        val user = api.login(LoginCredentials("ada@example.com", "secret", true))
        assertEquals("u1", user.id)
        assertEquals("ada@example.com", user.email)
        assertEquals("ada", user.name)
        assertEquals("/api/auth/login", server.takeRequest().path)

        server.enqueue(
            MockResponse()
                .setResponseCode(401)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"errorCode":"INVALID_CREDENTIALS","errorMessage":"Bad login"}""")
        )
        val err = runCatching { api.login(LoginCredentials("ada", "wrong", false)) }.exceptionOrNull() as ApiError
        assertEquals(401, err.status)
        assertEquals("Incorrect username or password", err.message)
    }

    @Test
    fun accountLifecycleEndpointsRoundTrip() = runTest {
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"registrationMode":"invite","emailVerificationRequired":false}""")
        )
        server.enqueue(
            MockResponse()
                .setResponseCode(201)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"user":{"id":"u2","username":"carol@example.com","emailVerified":false},"emailVerificationRequired":false,"signedIn":true}""")
        )
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"ok":true}""")
        )
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"confirmationToken":"del-tok-99","expiresAt":"2026-12-18T12:00:00Z"}""")
        )
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"ok":true}""")
        )

        val cfg = api.authConfig()
        assertEquals(RegistrationMode.INVITE, cfg.registrationMode)

        val reg = api.register(RegisterInput("carol@example.com", "password123", "WNK-ABCD"))
        assertTrue(reg.signedIn)
        assertEquals("u2", reg.user.id)
        assertEquals(false, reg.user.emailVerified)

        api.logoutAll()
        api.deleteAccount("password123")

        assertEquals("/api/auth/config", server.takeRequest().path)
        assertEquals("/api/auth/register", server.takeRequest().path)
        assertEquals("/api/auth/logout-all", server.takeRequest().path)
        assertEquals("/api/account/delete-confirmation", server.takeRequest().path)
        val deleteReq = server.takeRequest()
        assertEquals("DELETE", deleteReq.method)
        assertEquals("/api/account", deleteReq.path)
        assertEquals("del-tok-99", deleteReq.getHeader("X-Delete-Confirmation"))
    }

    @Test
    fun updateExpenseSerializesExplicitNullDescriptionAndParses422Envelope() = runTest {
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody(
                    """
                    {
                      "id":"e1","date":"2026-12-15","amount":12.5,"currency":"USD",
                      "category":"dining","description":null,"spentTime":null,
                      "createdAt":"2026-12-15T10:00:00Z","updatedAt":"2026-12-15T10:01:00Z"
                    }
                    """.trimIndent()
                )
        )
        val updated = api.updateExpense(
            "e1",
            ExpenseInput(
                date = "2026-12-15",
                spentTime = null,
                amount = BigDecimal("12.50"),
                currency = "USD",
                category = ExpenseCategory.DINING,
                description = null,
            ),
        )
        assertTrue(updated.amount.numericEquals(BigDecimal("12.50")))
        assertNull(updated.description)
        val req = server.takeRequest()
        assertEquals("/api/expenses/e1", req.path)
        val body = req.body.readUtf8()
        assertTrue("Expected explicit null description in PUT body: $body", body.contains("\"description\":null"))

        server.enqueue(
            MockResponse()
                .setResponseCode(422)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"errorCode":"VALIDATION_FAILED","errorMessage":"Invalid input","errorDetails":{"fields":{"amount":"Must be > 0"}}}""")
        )
        val err = runCatching {
            api.createExpense(
                ExpenseInput("2026-12-15", null, BigDecimal("0"), "USD", ExpenseCategory.OTHER, null)
            )
        }.exceptionOrNull() as ApiError
        assertEquals(422, err.status)
        assertEquals("VALIDATION_FAILED", err.code)
        assertEquals("Must be > 0", err.fields["amount"])
    }

    @Test
    fun parsesContextualEnumsLikeEquitySignalAndInvestorProfile403() = runTest {
        server.enqueue(
            MockResponse()
                .setResponseCode(200)
                .setHeader("Content-Type", "application/json")
                .setBody(
                    """
                    {
                      "ticker":"AAPL","signal":"BUY","score":4,"emoji":"📈",
                      "reasons":["Trend up"],"aiSummary":"Solid","aiNote":null,
                      "indicators":{"close":210.12,"volume":1000000,"volumeSpike":false}
                    }
                    """.trimIndent()
                )
        )
        val insight = api.analyzeEquity("aapl", ai = true)
        assertEquals("AAPL", insight.ticker)
        assertEquals(EquitySignal.BUY, insight.signal)
        assertTrue(insight.roundedClose.numericEquals(BigDecimal("210.12")))

        server.enqueue(
            MockResponse()
                .setResponseCode(403)
                .setHeader("Content-Type", "application/json")
                .setBody("""{"errorCode":"INVESTOR_PROFILE_REQUIRED","errorMessage":"Profile required"}""")
        )
        val err = runCatching {
            api.createExpense(
                ExpenseInput("2026-12-15", null, BigDecimal("5"), "USD", ExpenseCategory.DINING, null)
            )
        }.exceptionOrNull() as ApiError
        assertTrue(err.isInvestorProfileRequired)
    }
}
