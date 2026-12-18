import Foundation

enum LegalDocumentKind: String, Identifiable, Sendable {
    case privacyPolicy
    case termsOfService

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privacyPolicy: "Privacy Policy"
        case .termsOfService: "Terms of Service"
        }
    }

    var webPath: String {
        switch self {
        case .privacyPolicy: "/privacy"
        case .termsOfService: "/terms"
        }
    }

    var symbol: String {
        switch self {
        case .privacyPolicy: "checkmark.shield"
        case .termsOfService: "doc.text"
        }
    }

    var document: LegalDocumentContent {
        switch self {
        case .privacyPolicy: LegalDocuments.privacyPolicy
        case .termsOfService: LegalDocuments.termsOfService
        }
    }
}

struct LegalDocumentSection: Identifiable, Sendable {
    let id: String
    let heading: String
    let paragraphs: [String]
    let bullets: [String]
}

struct LegalDocumentContent: Sendable {
    let title: String
    let subtitle: String
    let effectiveDate: String
    let summary: String
    let sections: [LegalDocumentSection]
}

enum LegalDocuments {
    static let productName = "Wanaka Personal Financial"
    static let supportEmail = "support@wanaka.com.ar"

    static let privacyPolicy = LegalDocumentContent(
        title: "Privacy Policy",
        subtitle: "How \(productName) collects, uses, protects, and lets you export or erase your data.",
        effectiveDate: "December 18, 2026",
        summary: "We only store the personal and financial records you explicitly enter. We never ask for bank credentials, never sell your data, and let you export or permanently delete your account at any time.",
        sections: [
            LegalDocumentSection(
                id: "controller",
                heading: "1. Who we are & how to contact us",
                paragraphs: [
                    "\(productName) is a self-directed personal finance tracking application available on the web, iOS, iPadOS, macOS, and Android.",
                    "For privacy questions, GDPR/data-subject requests, or security concerns, contact us at \(supportEmail)."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "data-collected",
                heading: "2. Data you provide and how it is used",
                paragraphs: [
                    "We process only the information required to operate your private financial workspace and authenticate your sessions:"
                ],
                bullets: [
                    "Account credentials: your email/username, a bcrypt-hashed password (never stored in plain text), email verification state, and SHA-256 hashed session or single-use tokens.",
                    "Optional profile & preferences: name, email, phone numbers, address/city, gender, and preferred base display currency.",
                    "Financial records: assets, liabilities, dated valuations, daily expenses, shopping stores (including optional map coordinates you pick), products, shopping lists, behavioral spending nudges, and your annual investor risk profile assessment.",
                    "Operational logs: minimal request metadata (timestamps, status codes, and in-memory IP rate-limit counters) used strictly to prevent brute-force abuse and maintain reliability."
                ]
            ),
            LegalDocumentSection(
                id: "no-bank-scraping",
                heading: "3. What we do NOT collect",
                paragraphs: [
                    "We never ask for or store banking login credentials, credit card numbers, or government ID numbers. We do not show third-party ads, run cross-site ad trackers, or sell or rent your personal financial data."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "legal-bases",
                heading: "4. Legal bases for processing (GDPR)",
                paragraphs: [
                    "For users in the EEA, UK, or similar jurisdictions, we rely on:"
                ],
                bullets: [
                    "Contract performance (Art. 6(1)(b)): authentication, multi-device sync, net-worth calculations, spending analytics, and self-service exports.",
                    "Legitimate interests (Art. 6(1)(f)): securing accounts against unauthorized access, rate-limiting abuse, and service reliability.",
                    "Consent (Art. 6(1)(a)): optional device location centering on the store map picker and local nudge notifications, revocable anytime in system settings."
                ]
            ),
            LegalDocumentSection(
                id: "processors",
                heading: "5. Third-party services & sub-processors",
                paragraphs: [
                    "External services receive only the minimum non-personal parameters needed for each feature:"
                ],
                bullets: [
                    "FX & market-data providers (e.g., ExchangeRate-API, Frankfurter/ECB, Yahoo Finance, Twelve Data, EODHD): queried only with currency codes or public ticker symbols — never your identity, quantities, or balances.",
                    "Optional AI equity summaries (Anthropic Claude): receives only the public ticker symbol and computed technical indicators. Personal account details, balances, and expenses are never transmitted.",
                    "Transactional email delivery (e.g., Resend or Postmark): receives only your email address and the message needed for verification, password reset, invites, or security alerts."
                ]
            ),
            LegalDocumentSection(
                id: "security-retention",
                heading: "6. Security & data retention",
                paragraphs: [
                    "Every record is isolated per user account in PostgreSQL. Sessions use HttpOnly, SameSite=Lax cookies backed by SHA-256 hashed tokens and automatic expiration cleanup.",
                    "We retain your data while your account is active. When you delete your account, all associated records are permanently removed from the active database immediately."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "rights",
                heading: "7. Your privacy rights (Access, Portability & Erasure)",
                paragraphs: [
                    "You can exercise your GDPR rights directly in the app:"
                ],
                bullets: [
                    "Access & Portability (Art. 15 & 20): open Profile → Data & privacy → Export my data to save a complete JSON archive.",
                    "Rectification (Art. 16): edit or remove any profile field, holding, valuation, expense, shopping list, or assessment anytime.",
                    "Erasure (Art. 17): open Profile → Danger Zone → Delete account to permanently erase your account and all data.",
                    "Contact \(supportEmail) for privacy inquiries. EEA/UK users may also lodge a complaint with their local data protection authority."
                ]
            )
        ]
    )

    static let termsOfService = LegalDocumentContent(
        title: "Terms of Service",
        subtitle: "The rules, disclaimers, and responsibilities that govern your use of \(productName).",
        effectiveDate: "December 18, 2026",
        summary: "\(productName) is an informational personal-finance tracker. Investor profiles, target allocations, equity technical indicators, and AI summaries are for educational purposes only and are not financial, investment, or tax advice.",
        sections: [
            LegalDocumentSection(
                id: "acceptance",
                heading: "1. Acceptance of these terms",
                paragraphs: [
                    "By creating an account or using \(productName) on the web, iOS, iPadOS, macOS, or Android, you agree to these Terms of Service and our Privacy Policy."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "not-financial-advice",
                heading: "2. Not financial, investment, legal, or tax advice",
                paragraphs: [
                    "\(productName) is a self-directed tracking and educational tool. Nothing in the app — including Investor Profile risk tiers, suggested target allocations, equity technical indicators (RSI, MACD, Bollinger Bands, moving averages, BUY/HOLD/SELL signals), AI summaries, behavioral nudges, or net-worth calculations — constitutes personal financial, investment, legal, or tax advice, nor a solicitation to buy, sell, or hold any security.",
                    "You are solely responsible for your financial decisions. Past market performance and technical indicators do not guarantee future results. Consult a licensed financial or tax advisor before investing."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "accounts",
                heading: "3. Accounts & security responsibilities",
                paragraphs: [
                    "You are responsible for keeping your password confidential and for activity under your account. You can revoke all active sessions via Sign out everywhere, change your password, export your data, or delete your account from Profile."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "acceptable-use",
                heading: "4. Acceptable use",
                paragraphs: [
                    "You agree not to misuse the service, bypass authentication or rate limits, disrupt infrastructure, scrape upstream market-data endpoints through the API, or use the app unlawfully."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "third-party-data",
                heading: "5. Market data, FX rates & availability",
                paragraphs: [
                    "Foreign exchange rates and equity quotes come from third-party providers and may be delayed, cached, estimated, or temporarily unavailable. We do not guarantee uninterrupted uptime or real-time quote accuracy."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "ownership",
                heading: "6. Ownership of your data",
                paragraphs: [
                    "You retain full ownership of all financial records and personal content you enter. You grant us only the limited right to store, process, and display that data back to you to operate the service."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "liability",
                heading: "7. Disclaimer of warranties & limitation of liability",
                paragraphs: [
                    "To the maximum extent permitted by applicable law, \(productName) is provided \"AS IS\" and \"AS AVAILABLE\" without warranties of any kind. We are not liable for any indirect, incidental, consequential, or investment losses arising from reliance on calculations, market quotes, technical signals, or AI summaries."
                ],
                bullets: []
            ),
            LegalDocumentSection(
                id: "contact",
                heading: "8. Changes & contact",
                paragraphs: [
                    "We may update these Terms or the Privacy Policy as the product evolves, updating the effective date above. Continued use after updates constitutes acceptance.",
                    "Questions? Contact \(supportEmail)."
                ],
                bullets: []
            )
        ]
    )
}
