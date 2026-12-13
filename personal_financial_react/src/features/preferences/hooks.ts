import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { DEFAULT_PREFERENCES, preferencesApi, type Preferences } from './api'

const preferencesKey = ['preferences'] as const

export function usePreferences() {
  return useQuery({
    queryKey: preferencesKey,
    queryFn: () => preferencesApi.get(),
    staleTime: Infinity,
  })
}

/** The user's base currency; falls back to the default while preferences load. */
export function useBaseCurrency() {
  return usePreferences().data?.baseCurrency ?? DEFAULT_PREFERENCES.baseCurrency
}

/** Optimistic: the UI switches currency immediately and rolls back on failure. */
export function useUpdatePreferences() {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: preferencesApi.update,
    onMutate: async (next: Preferences) => {
      await queryClient.cancelQueries({ queryKey: preferencesKey })
      const previous = queryClient.getQueryData<Preferences>(preferencesKey)
      queryClient.setQueryData(preferencesKey, next)
      return { previous }
    },
    onError: (_error, _next, context) => {
      if (context?.previous) queryClient.setQueryData(preferencesKey, context.previous)
    },
    onSettled: () => queryClient.invalidateQueries({ queryKey: preferencesKey }),
  })
}
