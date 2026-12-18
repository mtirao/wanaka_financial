package com.mtirao.personalfinancial.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mtirao.personalfinancial.ui.theme.BrandEmerald

enum class LegalDocumentKind(val title: String) {
    PRIVACY_POLICY("Privacy Policy"),
    TERMS_OF_SERVICE("Terms of Service"),
}

private data class LegalSection(
    val heading: String,
    val paragraphs: List<String>,
    val bullets: List<String> = emptyList(),
)

private data class LegalDocumentContent(
    val title: String,
    val effectiveDate: String,
    val summary: String,
    val sections: List<LegalSection>,
)

private const val PRODUCT_NAME = "Wanaka Personal Financial"
private const val SUPPORT_EMAIL = "support@wanaka.com.ar"

private fun contentFor(kind: LegalDocumentKind): LegalDocumentContent = when (kind) {
    LegalDocumentKind.PRIVACY_POLICY -> LegalDocumentContent(
        title = "Privacy Policy",
        effectiveDate = "December 18, 2026",
        summary = "We only store the personal and financial records you explicitly enter. We never ask for bank credentials, never sell your data, and let you export or permanently delete your account at any time.",
        sections = listOf(
            LegalSection(
                heading = "1. Who we are & how to contact us",
                paragraphs = listOf(
                    "$PRODUCT_NAME is a self-directed personal finance tracking application available on the web, iOS, iPadOS, macOS, and Android.",
                    "For privacy questions, GDPR/data-subject requests, or security concerns, contact us at $SUPPORT_EMAIL.",
                ),
            ),
            LegalSection(
                heading = "2. Data you provide and how it is used",
                paragraphs = listOf("We process only the information required to operate your private financial workspace:"),
                bullets = listOf(
                    "Account credentials: your email/username, a bcrypt-hashed password (never plain text), email verification state, and SHA-256 hashed session or single-use tokens.",
                    "Optional profile & preferences: name, email, phone numbers, address/city, gender, and preferred base display currency.",
                    "Financial records: assets, liabilities, dated valuations, daily expenses, shopping stores (including optional map coordinates), products, shopping lists, behavioral nudges, and your annual investor risk profile.",
                    "Operational logs: minimal request metadata and in-memory IP rate-limit counters used strictly to prevent brute-force abuse and diagnose reliability issues.",
                ),
            ),
            LegalSection(
                heading = "3. What we do NOT collect",
                paragraphs = listOf(
                    "We never ask for or store banking login credentials, credit card numbers, or government ID numbers. We do not show third-party ads or sell or rent your financial data.",
                ),
            ),
            LegalSection(
                heading = "4. Third-party services & sub-processors",
                paragraphs = listOf("External services receive only the minimum non-personal parameters needed:"),
                bullets = listOf(
                    "FX & market-data providers (ExchangeRate-API, Frankfurter/ECB, Yahoo Finance, Twelve Data, EODHD): queried only with currency codes or public ticker symbols — never your identity or balances.",
                    "Optional AI equity summaries (Anthropic Claude): receives only the public ticker symbol and computed technical indicators — never your personal account or holdings data.",
                    "Transactional email providers (Resend / Postmark): receive only your email address and verification, password-reset, invite, or security notification messages.",
                ),
            ),
            LegalSection(
                heading = "5. Security, retention & your GDPR rights",
                paragraphs = listOf(
                    "All records are isolated per user account in PostgreSQL and protected with HttpOnly, SameSite=Lax cookies backed by SHA-256 hashed tokens.",
                ),
                bullets = listOf(
                    "Access & Portability (Art. 15 & 20): open Profile → Data & privacy → Export my data (JSON) to download a complete portable archive.",
                    "Rectification (Art. 16): edit or delete any record directly in the app.",
                    "Erasure (Art. 17): open Profile → Delete account permanently to immediately erase your account and all linked data.",
                    "Contact $SUPPORT_EMAIL for inquiries. EEA/UK users may also lodge a complaint with their local data protection authority.",
                ),
            ),
        ),
    )

    LegalDocumentKind.TERMS_OF_SERVICE -> LegalDocumentContent(
        title = "Terms of Service",
        effectiveDate = "December 18, 2026",
        summary = "$PRODUCT_NAME is an informational personal-finance tracker. Investor profiles, target allocations, equity technical indicators, and AI summaries are for educational purposes only and are not financial, investment, or tax advice.",
        sections = listOf(
            LegalSection(
                heading = "1. Acceptance of these terms",
                paragraphs = listOf(
                    "By creating an account or using $PRODUCT_NAME, you agree to these Terms of Service and our Privacy Policy.",
                ),
            ),
            LegalSection(
                heading = "2. Not financial, investment, legal, or tax advice",
                paragraphs = listOf(
                    "$PRODUCT_NAME is a self-directed tracking and educational tool. Nothing in the app — including Investor Profile risk tiers, suggested target allocations, equity technical indicators, BUY/HOLD/SELL signals, AI summaries, or behavioral nudges — constitutes personal financial, investment, legal, or tax advice.",
                    "You are solely responsible for your financial decisions. Past performance does not guarantee future results. Consult a licensed financial or tax advisor before investing.",
                ),
            ),
            LegalSection(
                heading = "3. Accounts, acceptable use & data ownership",
                paragraphs = listOf(
                    "Keep your credentials confidential and do not abuse API rate limits or attempt unauthorized access. You retain full ownership of all financial data you enter and may export or delete it at any time from Profile.",
                ),
            ),
            LegalSection(
                heading = "4. Third-party data & limitation of liability",
                paragraphs = listOf(
                    "FX rates and market quotes come from third-party providers and may be delayed, cached, or temporarily unavailable. To the maximum extent permitted by law, $PRODUCT_NAME is provided \"AS IS\" without warranties, and we are not liable for investment or consequential losses.",
                    "Questions? Contact $SUPPORT_EMAIL.",
                ),
            ),
        ),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LegalDocumentSheet(
    kind: LegalDocumentKind,
    onDismiss: () -> Unit,
) {
    val doc = contentFor(kind)
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(doc.title, style = MaterialTheme.typography.titleLarge)
                    Text(
                        "Effective ${doc.effectiveDate}",
                        style = MaterialTheme.typography.labelMedium,
                        color = BrandEmerald,
                    )
                }
                TextButton(onClick = onDismiss) { Text("Done") }
            }

            Surface(
                shape = RoundedCornerShape(14.dp),
                color = BrandEmerald.copy(alpha = 0.09f),
                border = BorderStroke(1.dp, BrandEmerald.copy(alpha = 0.25f)),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("SUMMARY", style = MaterialTheme.typography.labelSmall, color = BrandEmerald, fontWeight = FontWeight.SemiBold)
                    Text(doc.summary, style = MaterialTheme.typography.bodyMedium)
                }
            }

            doc.sections.forEach { section ->
                SectionCard {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(section.heading, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                        section.paragraphs.forEach { paragraph ->
                            Text(
                                paragraph,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        section.bullets.forEach { bullet ->
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.Top,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .padding(top = 6.dp)
                                        .size(6.dp)
                                        .clip(CircleShape)
                                        .background(BrandEmerald),
                                )
                                Text(
                                    bullet,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
