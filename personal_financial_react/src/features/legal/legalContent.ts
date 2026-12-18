export interface LegalSection {
  id: string
  heading: string
  paragraphs: string[]
  bullets?: string[]
}

export interface LegalDocument {
  slug: 'privacy' | 'terms'
  title: string
  subtitle: string
  effectiveDate: string
  summary: string
  sections: LegalSection[]
}

export const SUPPORT_EMAIL =
  (import.meta.env.VITE_SUPPORT_EMAIL as string | undefined)?.trim() || 'support@wanaka.com.ar'

export const PRODUCT_NAME = 'Wanaka Personal Financial'

export const PRIVACY_POLICY: LegalDocument = {
  slug: 'privacy',
  title: 'Privacy Policy',
  subtitle: 'How Wanaka Personal Financial collects, uses, protects, and lets you export or erase your data.',
  effectiveDate: 'December 18, 2026',
  summary:
    'We only store the personal and financial records you explicitly enter. We never ask for bank credentials, never sell your data, and let you export or permanently delete your account at any time.',
  sections: [
    {
      id: 'controller',
      heading: '1. Who we are & how to contact us',
      paragraphs: [
        `${PRODUCT_NAME} is a self-directed personal finance tracking application available on the web, iOS, iPadOS, macOS, and Android.`,
        `For privacy questions, GDPR/data-subject requests, or security concerns, contact us at ${SUPPORT_EMAIL}.`,
      ],
    },
    {
      id: 'data-collected',
      heading: '2. Data you provide and how it is used',
      paragraphs: [
        'We process only the information required to operate your private financial workspace and authenticate your sessions:',
      ],
      bullets: [
        'Account credentials: your email/username, a bcrypt-hashed password (never stored in plain text), email verification state, and SHA-256 hashed session or single-use verification/reset tokens.',
        'Optional profile & preferences: name, email, phone numbers, address/city, gender, and preferred base display currency.',
        'Financial records: assets, liabilities, dated valuations, daily expenses, shopping stores (including optional map coordinates you pick), product catalog items, shopping lists, behavioral spending nudges, and your annual investor risk profile assessment.',
        'Operational logs: minimal request metadata (timestamps, HTTP status codes, and IP-based rate-limit counters held in memory) used strictly to prevent brute-force abuse and diagnose reliability issues.',
      ],
    },
    {
      id: 'no-bank-scraping',
      heading: '3. What we do NOT collect',
      paragraphs: [
        'We never ask for or store your banking login credentials, credit card numbers, or government identification numbers. We do not show third-party ads, run cross-site ad trackers, or sell or rent your personal financial data to data brokers.',
      ],
    },
    {
      id: 'legal-bases',
      heading: '4. Legal bases for processing (GDPR)',
      paragraphs: [
        'If you reside in the European Economic Area (EEA), the United Kingdom, or a jurisdiction with comparable privacy laws, we process your data under the following legal bases:',
      ],
      bullets: [
        'Contract performance (Art. 6(1)(b)): providing account authentication, multi-device sync, net-worth calculations, spending analytics, and self-service exports.',
        'Legitimate interests (Art. 6(1)(f)): securing accounts against unauthorized access, rate-limiting abuse, and maintaining service reliability.',
        'Consent (Art. 6(1)(a)): optional features such as device location centering when picking a store on the map or local nudge notifications, which you can revoke in your device settings at any time.',
      ],
    },
    {
      id: 'processors',
      heading: '5. Third-party services & sub-processors',
      paragraphs: [
        'To deliver exchange rates, market indicators, optional AI summaries, and transactional emails, the server communicates with external providers using only the minimum data needed:',
      ],
      bullets: [
        'Foreign exchange & market data providers (e.g., ExchangeRate-API, Frankfurter/ECB, Yahoo Finance, Twelve Data, or EODHD): queried only with currency codes or public equity ticker symbols — never your identity, holdings quantities, or balances.',
        'Optional AI equity summaries (Anthropic Claude): when enabled and requested, only the public ticker symbol and computed technical indicators are sent to generate a short educational summary. Personal account details, portfolio balances, and expenses are never transmitted.',
        'Transactional email delivery (e.g., Resend or Postmark): receives only your email address and the message required for email verification, password reset, invite delivery, or security notifications.',
      ],
    },
    {
      id: 'security-retention',
      heading: '6. Security & data retention',
      paragraphs: [
        'Every financial record is isolated per user account in PostgreSQL. Web and native sessions rely on HttpOnly, SameSite=Lax cookies backed by SHA-256 hashed tokens, strict CSRF origin checks, and automatic expiration cleanup.',
        'We retain your records for as long as your account remains active. Expired sessions and single-use tokens are purged automatically. When you delete your account, all associated records are permanently removed from the active database immediately.',
      ],
    },
    {
      id: 'rights',
      heading: '7. Your privacy rights (Access, Portability & Erasure)',
      paragraphs: [
        'You control your data directly inside the app without needing to file a support ticket:',
      ],
      bullets: [
        'Access & Data Portability (GDPR Art. 15 & Art. 20): open Profile -> Data & privacy -> Export my data to download a complete, machine-readable JSON archive of your account and financial records at any time.',
        'Rectification (Art. 16): edit or delete any profile field, holding, valuation, expense, shopping list, or investor assessment directly in the app.',
        'Erasure (Art. 17): open Profile -> Danger zone -> Delete account to permanently erase your account and every linked record.',
        `Questions or complaints: email ${SUPPORT_EMAIL}. EEA/UK users also have the right to lodge a complaint with their local data protection authority.`,
      ],
    },
  ],
}

export const TERMS_OF_SERVICE: LegalDocument = {
  slug: 'terms',
  title: 'Terms of Service',
  subtitle: 'The rules, disclaimers, and responsibilities that govern your use of Wanaka Personal Financial.',
  effectiveDate: 'December 18, 2026',
  summary:
    'Wanaka Personal Financial is an informational personal-finance tracker. Investor profiles, target allocations, equity technical indicators, and AI summaries are for educational purposes only and are not financial, investment, or tax advice.',
  sections: [
    {
      id: 'acceptance',
      heading: '1. Acceptance of these terms',
      paragraphs: [
        `By creating an account or using ${PRODUCT_NAME} on the web, iOS, iPadOS, macOS, or Android, you agree to these Terms of Service and our Privacy Policy.`,
      ],
    },
    {
      id: 'not-financial-advice',
      heading: '2. Not financial, investment, legal, or tax advice',
      paragraphs: [
        `${PRODUCT_NAME} is a self-directed tracking and educational software tool. Nothing displayed in the application — including your Investor Profile risk tier, suggested target asset allocation, equity technical indicators (RSI, MACD, Bollinger Bands, moving averages, BUY/HOLD/SELL signals), AI-generated narratives, behavioral nudges, or net-worth projections — constitutes personal financial, investment, legal, or tax advice, nor a recommendation or solicitation to buy, sell, or hold any security.`,
        'You are solely responsible for your financial decisions. Past market performance and technical indicators do not guarantee future results. Consult a qualified, licensed financial or tax advisor before making investment decisions.',
      ],
    },
    {
      id: 'accounts',
      heading: '3. Accounts & security responsibilities',
      paragraphs: [
        'You must provide accurate registration information, choose a strong password, and keep your account credentials confidential. You are responsible for activity under your account and should notify us promptly if you suspect unauthorized access.',
        'You can revoke all active sessions at any time via Sign out everywhere, change your password, export your data, or permanently delete your account from Profile.',
      ],
    },
    {
      id: 'acceptable-use',
      heading: '4. Acceptable use',
      paragraphs: [
        'You agree not to misuse the service, attempt to bypass authentication or rate limits, probe or disrupt infrastructure, automate bulk scraping of upstream market-data endpoints through the API, or use the application for unlawful activity.',
      ],
    },
    {
      id: 'third-party-data',
      heading: '5. Market data, FX rates & service availability',
      paragraphs: [
        'Foreign exchange rates and equity market quotes are sourced from third-party providers and may be delayed, cached, estimated, or temporarily unavailable. We do not guarantee uninterrupted uptime or the real-time accuracy of third-party quotes.',
      ],
    },
    {
      id: 'your-data',
      heading: '6. Ownership of your data',
      paragraphs: [
        'You retain full ownership of all financial records and personal content you enter into the service. You grant us only the limited right to store, process, and display that data back to you to operate the application.',
      ],
    },
    {
      id: 'liability',
      heading: '7. Disclaimer of warranties & limitation of liability',
      paragraphs: [
        `To the maximum extent permitted by applicable law, ${PRODUCT_NAME} is provided on an "AS IS" and "AS AVAILABLE" basis without warranties of any kind. We are not liable for any indirect, incidental, special, consequential, or investment losses arising from your reliance on calculations, market quotes, technical signals, or AI summaries.`,
      ],
    },
    {
      id: 'changes-contact',
      heading: '8. Changes & contact',
      paragraphs: [
        'We may update these Terms or the Privacy Policy as the product evolves, updating the effective date at the top of the page. Continued use of the service after changes take effect constitutes acceptance of the revised Terms.',
        `If you have questions about these Terms, contact ${SUPPORT_EMAIL}.`,
      ],
    },
  ],
}
