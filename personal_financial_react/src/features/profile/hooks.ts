import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { signOutLocally, useCurrentUser } from '@/features/auth/useAuth'
import { ApiError } from '@/lib/http'
import { profileApi } from './api'
import type { Profile } from './types'

export const profileKey = ['profile'] as const

/**
 * The signed-in user's profile (`null` = no profile yet). A 401 means the session is gone (expired
 * or signed out elsewhere), so the user is marked signed out and the route guards send them to
 * /login.
 */
export function useProfile() {
  const queryClient = useQueryClient()
  const { data: user } = useCurrentUser()
  return useQuery({
    queryKey: profileKey,
    enabled: !!user,
    staleTime: 5 * 60 * 1000,
    // Only network failures are worth retrying; an HTTP error (404 no profile, 401 signed out)
    // will not change on its own and would just hammer the backend.
    retry: (failures, error) =>
      !(error instanceof ApiError && error.status !== undefined) && failures < 2,
    queryFn: async () => {
      try {
        return await profileApi.me()
      } catch (error) {
        if (error instanceof ApiError && error.status === 401) {
          signOutLocally(queryClient)
        }
        throw error
      }
    },
  })
}

/**
 * Creates the profile when the user has none, otherwise replaces it. On success the cached
 * profile is set to what was saved and refetched. A 401 signs the user out (see useProfile).
 */
export function useSaveProfile(mode: 'create' | 'update') {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (profile: Profile) =>
      mode === 'create' ? profileApi.create(profile) : profileApi.update(profile),
    onSuccess: (_result, profile) => {
      queryClient.setQueryData(profileKey, profile)
      void queryClient.invalidateQueries({ queryKey: profileKey })
    },
    onError: (error) => {
      if (!(error instanceof ApiError)) return
      if (error.status === 401) signOutLocally(queryClient)
      // Created/deleted elsewhere: reload so the page reflects what really exists.
      if (error.status === 409 || error.status === 404) {
        void queryClient.invalidateQueries({ queryKey: profileKey })
      }
    },
  })
}

/** "First Last" from the profile, falling back to the session name. */
export function displayName(profile: Profile | null | undefined, fallback: string) {
  const full = [profile?.firstname, profile?.lastname].filter(Boolean).join(' ').trim()
  return full || fallback
}

export function initialsOf(name: string) {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .map((part) => part[0])
    .slice(0, 2)
    .join('')
    .toUpperCase()
}
