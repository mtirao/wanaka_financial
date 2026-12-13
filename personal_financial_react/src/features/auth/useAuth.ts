import { useMutation, useQuery, useQueryClient, type QueryClient } from '@tanstack/react-query'
import { authApi } from './api'

export const authKeys = {
  me: ['auth', 'me'] as const,
}

/** Current session user (`null` when logged out). */
export function useCurrentUser() {
  return useQuery({
    queryKey: authKeys.me,
    queryFn: () => authApi.me(),
    staleTime: 5 * 60 * 1000,
    retry: false,
  })
}

/**
 * Marks the user signed out and drops every cached query, so the next person to sign in in this
 * tab never sees the previous user's data (preferences are cached indefinitely, for example).
 */
export function signOutLocally(queryClient: QueryClient) {
  queryClient.removeQueries({ predicate: (query) => query.queryKey[0] !== 'auth' })
  queryClient.setQueryData(authKeys.me, null)
}

export function useLogin() {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: authApi.login,
    onSuccess: (user) => {
      // Belt and braces: whatever ended the previous session, start from an empty cache.
      queryClient.removeQueries({ predicate: (query) => query.queryKey[0] !== 'auth' })
      queryClient.setQueryData(authKeys.me, user)
    },
  })
}

export function useLogout() {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: authApi.logout,
    onSettled: () => {
      queryClient.clear()
      queryClient.setQueryData(authKeys.me, null)
    },
  })
}
