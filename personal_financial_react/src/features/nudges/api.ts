import { http, request } from '@/lib/http'
import { isMockApi } from '@/lib/mock'
import { mockNudgesApi } from './mockApi'
import type {
  NudgeDashboard,
  NudgeGoal,
  NudgeLog,
  NudgePrediction,
  ResolveNudgeInput,
  UpsertNudgeGoalInput,
} from './types'

/**
 * Backend contract (wanaka_personal_financial; session cookie, ungated by investor profile):
 *   GET  /nudges                                         -> 200 NudgeDashboard
 *   PUT  /nudges/goal                                    UpsertNudgeGoalInput -> 200 NudgeGoal
 *   POST /nudges/analyze?tzOffsetMinutes=&lookbackDays=  -> 200 NudgePrediction | 422
 *   GET  /nudges/history?limit=                          -> 200 NudgeLog[]
 *   POST /nudges/:id/resolve                             ResolveNudgeInput -> 200 NudgeLog | 404 | 409
 */
export interface NudgesApi {
  dashboard(): Promise<NudgeDashboard>
  saveGoal(input: UpsertNudgeGoalInput): Promise<NudgeGoal>
  analyze(tzOffsetMinutes: number, lookbackDays?: number): Promise<NudgePrediction>
  resolve(id: string, input: ResolveNudgeInput): Promise<NudgeLog>
}

const httpNudgesApi: NudgesApi = {
  dashboard: () => request(http.get<NudgeDashboard>('/nudges')),
  saveGoal: (input) => request(http.put<NudgeGoal>('/nudges/goal', input)),
  analyze: (tzOffsetMinutes, lookbackDays) =>
    request(
      http.post<NudgePrediction>('/nudges/analyze', null, {
        params: { tzOffsetMinutes, ...(lookbackDays ? { lookbackDays } : {}) },
      }),
    ),
  resolve: (id, input) => request(http.post<NudgeLog>(`/nudges/${id}/resolve`, input)),
}

export const nudgesApi: NudgesApi = isMockApi ? mockNudgesApi : httpNudgesApi
