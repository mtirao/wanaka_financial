import { ArrowLeft, FileText, Mail, ShieldCheck } from 'lucide-react'
import { Link } from 'react-router-dom'
import { Logo } from '@/components/Logo'
import { Card } from '@/components/ui/Card'
import { useCurrentUser } from '@/features/auth/useAuth'
import { PRODUCT_NAME, SUPPORT_EMAIL, type LegalDocument } from './legalContent'

const CURRENT_YEAR = new Date().getFullYear()

export function LegalDocumentPage({ document }: { document: LegalDocument }) {
  const { data: user } = useCurrentUser()
  const backTo = user ? '/profile' : '/'
  const backLabel = user ? 'Back to profile' : 'Back to home'
  const otherSlug = document.slug === 'privacy' ? '/terms' : '/privacy'
  const otherLabel = document.slug === 'privacy' ? 'Terms of Service' : 'Privacy Policy'
  const Icon = document.slug === 'privacy' ? ShieldCheck : FileText

  return (
    <div className="min-h-full bg-slate-50 text-slate-900 dark:bg-slate-950 dark:text-slate-100">
      <header className="sticky top-0 z-20 border-b border-slate-200 bg-white/85 backdrop-blur-lg dark:border-slate-800 dark:bg-slate-950/85">
        <div className="mx-auto flex h-16 max-w-4xl items-center justify-between gap-4 px-4 sm:px-6">
          <Link
            to={user ? '/overview' : '/'}
            className="rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand-500"
          >
            <Logo compact />
          </Link>
          <div className="flex items-center gap-4 text-sm">
            <Link
              to={otherSlug}
              className="font-medium text-slate-600 transition-colors hover:text-slate-900 dark:text-slate-400 dark:hover:text-white"
            >
              {otherLabel}
            </Link>
            <Link
              to={backTo}
              className="inline-flex items-center gap-1.5 font-medium text-brand-600 transition-colors hover:text-brand-700 dark:text-brand-400"
            >
              <ArrowLeft className="size-4" aria-hidden />
              {backLabel}
            </Link>
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-4xl px-4 py-10 sm:px-6 sm:py-14">
        <div className="mb-8 space-y-3">
          <div className="inline-flex items-center gap-2 rounded-full bg-brand-50 px-3 py-1 text-xs font-semibold text-brand-700 dark:bg-brand-500/15 dark:text-brand-300">
            <Icon className="size-3.5" aria-hidden />
            Effective {document.effectiveDate}
          </div>
          <h1 className="text-3xl font-bold tracking-tight sm:text-4xl">{document.title}</h1>
          <p className="max-w-2xl text-base text-slate-600 dark:text-slate-400">{document.subtitle}</p>
        </div>

        <Card className="mb-8 border-brand-200/80 bg-brand-50/50 p-5 sm:p-6 dark:border-brand-500/20 dark:bg-brand-500/10">
          <p className="text-xs font-semibold uppercase tracking-wide text-brand-700 dark:text-brand-300">
            Summary
          </p>
          <p className="mt-1.5 text-sm leading-relaxed text-slate-700 dark:text-slate-200">
            {document.summary}
          </p>
        </Card>

        <div className="space-y-6">
          {document.sections.map((section) => (
            <Card key={section.id} className="p-5 sm:p-6">
              <h2 className="text-lg font-semibold tracking-tight">{section.heading}</h2>
              <div className="mt-3 space-y-3 text-sm leading-relaxed text-slate-600 dark:text-slate-300">
                {section.paragraphs.map((paragraph) => (
                  <p key={paragraph}>{paragraph}</p>
                ))}
                {section.bullets && (
                  <ul className="space-y-2 pt-1">
                    {section.bullets.map((bullet) => (
                      <li key={bullet} className="flex items-start gap-2.5">
                        <span
                          className="mt-2 size-1.5 shrink-0 rounded-full bg-brand-500"
                          aria-hidden
                        />
                        <span>{bullet}</span>
                      </li>
                    ))}
                  </ul>
                )}
              </div>
            </Card>
          ))}
        </div>

        <footer className="mt-10 flex flex-wrap items-center justify-between gap-4 border-t border-slate-200 pt-6 text-xs text-slate-500 dark:border-slate-800 dark:text-slate-400">
          <p>
            © {CURRENT_YEAR} {PRODUCT_NAME}. Informational personal finance tracking —
            not financial advice.
          </p>
          <div className="flex flex-wrap items-center gap-4">
            <a
              href={`mailto:${SUPPORT_EMAIL}`}
              className="inline-flex items-center gap-1.5 font-medium text-brand-600 hover:text-brand-700 dark:text-brand-400"
            >
              <Mail className="size-3.5" aria-hidden />
              {SUPPORT_EMAIL}
            </a>
            <Link to={otherSlug} className="font-medium hover:text-slate-900 dark:hover:text-white">
              {otherLabel}
            </Link>
          </div>
        </footer>
      </main>
    </div>
  )
}
