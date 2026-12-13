import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { investorProfileApi } from './api'
import { standingOf, type InvestorProfileStanding } from './policy'
import type { AssessmentInput, InvestorProfile } from './types'

export const investorProfileKey = ['investor-profile'] as const

/** The user's investor profile (`null` = no assessment yet). */
export const investorProfileQuery = {
  queryKey: investorProfileKey,
  queryFn: () => investorProfileApi.get(),
}

export function useInvestorProfile() {
  return useQuery(investorProfileQuery)
}

/** Scores an assessment; the result replaces the cached profile. */
export function useAssessInvestorProfile() {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (input: AssessmentInput) => investorProfileApi.assess(input),
    onSuccess: (profile) => queryClient.setQueryData(investorProfileKey, profile),
  })
}

/** Where the user stands with the yearly investor-profile requirement (see policy.ts). */
export function useInvestorProfileStanding(): { standing: InvestorProfileStanding; profile: InvestorProfile | null | undefined } {
  const { data: profile, isPending, isError } = useInvestorProfile()
  if (isPending) return { standing: 'loading', profile }
  if (isError) return { standing: 'unknown', profile }
  return { standing: standingOf(profile), profile }
}
