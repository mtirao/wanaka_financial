import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { nudgesApi } from './api'
import type { ResolveNudgeInput, UpsertNudgeGoalInput } from './types'

export const NUDGES_KEY = ['nudges'] as const

export function useNudgeDashboard() {
  return useQuery({
    queryKey: NUDGES_KEY,
    queryFn: () => nudgesApi.dashboard(),
  })
}

export function useSaveNudgeGoal() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: UpsertNudgeGoalInput) => nudgesApi.saveGoal(input),
    onSuccess: () => qc.invalidateQueries({ queryKey: NUDGES_KEY }),
  })
}

export function useAnalyzeNudges() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (lookbackDays?: number) => {
      // JS getTimezoneOffset() returns UTC - local (e.g. -60 for UTC+1); backend expects local - UTC.
      const tzOffsetMinutes = -new Date().getTimezoneOffset()
      return nudgesApi.analyze(tzOffsetMinutes, lookbackDays)
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: NUDGES_KEY }),
  })
}

export function useResolveNudge() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: ({ id, input }: { id: string; input: ResolveNudgeInput }) =>
      nudgesApi.resolve(id, input),
    onSuccess: () => qc.invalidateQueries({ queryKey: NUDGES_KEY }),
  })
}
