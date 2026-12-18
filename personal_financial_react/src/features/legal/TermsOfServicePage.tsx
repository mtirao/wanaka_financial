import { LegalDocumentPage } from './LegalDocumentPage'
import { TERMS_OF_SERVICE } from './legalContent'

export function TermsOfServicePage() {
  return <LegalDocumentPage document={TERMS_OF_SERVICE} />
}
