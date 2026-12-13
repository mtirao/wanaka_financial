import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { assetsApi } from './api'
import type { Asset, AssetKind, CreateValuationInput, UpdateAssetInput } from './types'

/** Root key of the net-worth queries (kept here to avoid a circular import). */
export const NET_WORTH_KEY = ['net-worth'] as const

export const assetKeys = {
  all: ['assets'] as const,
  detail: (id: string) => ['assets', id] as const,
  valuations: (id: string) => ['assets', id, 'valuations'] as const,
  equityInsight: (ticker: string, ai: boolean) =>
    ['equities', 'analyze', ticker.trim().toUpperCase(), ai] as const,
}

export function useAssets() {
  return useQuery({ queryKey: assetKeys.all, queryFn: () => assetsApi.list() })
}

/** Assets or debts only (one request shared by both, filtered client-side). */
export function useAssetsOfKind(kind: AssetKind) {
  return useQuery({
    queryKey: assetKeys.all,
    queryFn: () => assetsApi.list(),
    select: (assets) => assets.filter((asset) => asset.kind === kind),
  })
}

export function useAsset(id: string) {
  return useQuery({ queryKey: assetKeys.detail(id), queryFn: () => assetsApi.get(id) })
}

export function useValuations(assetId: string) {
  return useQuery({
    queryKey: assetKeys.valuations(assetId),
    queryFn: () => assetsApi.listValuations(assetId),
  })
}

/** Any change to an asset or its history can move totals and net worth, so refresh both. */
function useInvalidateAssets() {
  const queryClient = useQueryClient()
  return () =>
    Promise.all([
      queryClient.invalidateQueries({ queryKey: assetKeys.all }),
      queryClient.invalidateQueries({ queryKey: NET_WORTH_KEY }),
    ])
}

export function useCreateAsset() {
  const invalidate = useInvalidateAssets()
  return useMutation({ mutationFn: assetsApi.create, onSuccess: invalidate })
}

export function useUpdateAsset(id: string) {
  const invalidate = useInvalidateAssets()
  return useMutation({
    mutationFn: (input: UpdateAssetInput) => assetsApi.update(id, input),
    onSuccess: invalidate,
  })
}

export function useDeleteAsset(id: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: () => assetsApi.remove(id),
    onSuccess: () => {
      queryClient.removeQueries({ queryKey: assetKeys.detail(id) })
      queryClient.setQueryData<Asset[]>(assetKeys.all, (assets) =>
        assets?.filter((asset) => asset.id !== id),
      )
      void queryClient.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function useAddValuation(assetId: string) {
  const invalidate = useInvalidateAssets()
  return useMutation({
    mutationFn: (input: CreateValuationInput) => assetsApi.addValuation(assetId, input),
    onSuccess: invalidate,
  })
}

export function useUpdateValuation(assetId: string) {
  const invalidate = useInvalidateAssets()
  return useMutation({
    mutationFn: ({ valuationId, input }: { valuationId: string; input: CreateValuationInput }) =>
      assetsApi.updateValuation(assetId, valuationId, input),
    onSuccess: invalidate,
  })
}

export function useDeleteValuation(assetId: string) {
  const invalidate = useInvalidateAssets()
  return useMutation({
    mutationFn: (valuationId: string) => assetsApi.removeValuation(assetId, valuationId),
    onSuccess: invalidate,
  })
}

export function useEquityInsight(ticker: string, { ai = true, enabled = true } = {}) {
  const normalized = ticker.trim().toUpperCase()
  return useQuery({
    queryKey: assetKeys.equityInsight(normalized, ai),
    queryFn: () => assetsApi.analyzeEquity(normalized, ai),
    enabled: enabled && normalized.length > 0,
    staleTime: 5 * 60 * 1000,
    retry: false,
  })
}
