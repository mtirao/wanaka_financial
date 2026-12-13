import { createContext, useContext } from 'react'

/** The investor profile page with the assessment already open. */
export const ASSESS_PATH = '/investor-profile?assess=1'

/**
 * `guard(action)`: runs `action` when the user may record information, otherwise explains that
 * the investor profile must be completed (or reviewed) first. Provided by
 * `InvestorProfileGateProvider` (in AppLayout); outside it the action just runs.
 */
export const InvestorProfileGateContext = createContext<(action: () => void) => void>((action) => action())

export const useRequireInvestorProfile = () => useContext(InvestorProfileGateContext)
