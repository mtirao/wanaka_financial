import { useQuery } from '@tanstack/react-query'
import { fxApi } from './api'

export function useFxRates(base: string) {
  return useQuery({
    queryKey: ['fx', base],
    queryFn: () => fxApi.getRates(base),
    staleTime: 60 * 60 * 1000,
  })
}
