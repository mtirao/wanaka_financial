import { useQuery } from '@tanstack/react-query'
import { NET_WORTH_KEY } from '@/features/assets/hooks'
import { netWorthApi } from './api'

export function useNetWorth(currency: string) {
  return useQuery({
    queryKey: [...NET_WORTH_KEY, currency],
    queryFn: () => netWorthApi.get(currency),
  })
}
