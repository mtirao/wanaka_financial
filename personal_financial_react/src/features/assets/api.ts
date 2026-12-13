import { http, request } from '@/lib/http'
import { isMockApi } from '@/lib/mock'
import { mockAssetsApi } from './mockApi'
import type {
  Asset,
  CreateAssetInput,
  CreateValuationInput,
  EquityInsight,
  UpdateAssetInput,
  Valuation,
} from './types'

/**
 * Backend contract (wanaka_personal_financial; session cookie, 401 when missing). Every
 * row belongs to the signed-in user. Updates also accept PUT; validation errors are
 * 422 VALIDATION_FAILED with per-field messages.
 * Creating or changing (POST/PUT/PATCH) needs an investor profile assessed in the last year,
 * else 403 INVESTOR_PROFILE_REQUIRED | INVESTOR_PROFILE_EXPIRED (see investor-profile/policy.ts).
 *   GET    /assets                             -> 200 Asset[]
 *   POST   /assets                             CreateAssetInput -> 201 Asset (creates the first valuation)
 *   GET    /assets/:id                         -> 200 Asset | 404
 *   PATCH  /assets/:id                         UpdateAssetInput -> 200 Asset
 *   DELETE /assets/:id                         -> 204 (deletes its valuations too)
 *   GET    /assets/:id/valuations              -> 200 Valuation[] (newest valuedAt first)
 *   POST   /assets/:id/valuations              CreateValuationInput -> 201 Valuation | 409 date already recorded
 *   PUT    /assets/:id/valuations/:valId       CreateValuationInput -> 200 Valuation | 404 | 409
 *   DELETE /assets/:id/valuations/:valId       -> 204 | 409 if it is the asset's only valuation
 *   GET    /equities/analyze/:ticker?ai=true   -> 200 EquityInsight | 400 INVALID_TICKER | 404 EQUITY_DATA_NOT_FOUND
 */
export interface AssetsApi {
  list(): Promise<Asset[]>
  get(id: string): Promise<Asset>
  create(input: CreateAssetInput): Promise<Asset>
  update(id: string, input: UpdateAssetInput): Promise<Asset>
  remove(id: string): Promise<void>
  listValuations(assetId: string): Promise<Valuation[]>
  addValuation(assetId: string, input: CreateValuationInput): Promise<Valuation>
  updateValuation(assetId: string, valuationId: string, input: CreateValuationInput): Promise<Valuation>
  removeValuation(assetId: string, valuationId: string): Promise<void>
  analyzeEquity(ticker: string, ai?: boolean): Promise<EquityInsight>
}

const httpAssetsApi: AssetsApi = {
  list: () => request(http.get<Asset[]>('/assets')),
  get: (id) => request(http.get<Asset>(`/assets/${id}`)),
  create: (input) => request(http.post<Asset>('/assets', input)),
  update: (id, input) => request(http.patch<Asset>(`/assets/${id}`, input)),
  remove: (id) => request(http.delete<void>(`/assets/${id}`)),
  listValuations: (assetId) => request(http.get<Valuation[]>(`/assets/${assetId}/valuations`)),
  addValuation: (assetId, input) =>
    request(http.post<Valuation>(`/assets/${assetId}/valuations`, input)),
  updateValuation: (assetId, valuationId, input) =>
    request(http.put<Valuation>(`/assets/${assetId}/valuations/${valuationId}`, input)),
  removeValuation: (assetId, valuationId) =>
    request(http.delete<void>(`/assets/${assetId}/valuations/${valuationId}`)),
  analyzeEquity: (ticker, ai = true) =>
    request(
      http.get<EquityInsight>(`/equities/analyze/${encodeURIComponent(ticker.trim().toUpperCase())}`, {
        params: { ai },
      }),
    ),
}

export const assetsApi: AssetsApi = isMockApi ? mockAssetsApi : httpAssetsApi
