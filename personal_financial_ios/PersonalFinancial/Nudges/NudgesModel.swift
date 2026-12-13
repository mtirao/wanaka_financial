import Foundation
import Observation
import PersonalFinancialKit

@Observable
@MainActor
final class NudgesModel {
    private let session: SessionStore

    private(set) var dashboard: NudgeDashboard?
    private(set) var freshPrediction: NudgePrediction?
    private(set) var isLoading = false
    private(set) var isAnalyzing = false
    private(set) var isSavingGoal = false
    private(set) var resolvingId: String?
    private(set) var loadError: String?
    var actionError: String?
    var statusNotice: String?

    init(session: SessionStore) {
        self.session = session
    }

    func load() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        await NudgeNotificationScheduler.shared.refreshStatus()
        do {
            dashboard = try await session.run { try await $0.nudgeDashboard() }
        } catch let error as APIError {
            loadError = error.errorDescription
        } catch {
            loadError = error.localizedDescription
        }
    }

    func saveGoal(_ input: UpsertNudgeGoalInput) async -> Bool {
        isSavingGoal = true
        actionError = nil
        defer { isSavingGoal = false }

        do {
            _ = try await session.run { try await $0.saveNudgeGoal(input) }
            if !input.notificationsEnabled {
                await NudgeNotificationScheduler.shared.cancelScheduledNudge()
            }
            await load()
            return true
        } catch let error as APIError {
            actionError = error.errorDescription
            return false
        } catch {
            actionError = error.localizedDescription
            return false
        }
    }

    func runAnalysis(lookbackDays: Int = 90) async {
        isAnalyzing = true
        actionError = nil
        statusNotice = nil
        defer { isAnalyzing = false }

        let tzOffsetMinutes = TimeZone.current.secondsFromGMT() / 60
        do {
            let prediction = try await session.run {
                try await $0.analyzeNudges(tzOffsetMinutes: tzOffsetMinutes, lookbackDays: lookbackDays)
            }
            freshPrediction = prediction
            let notificationsOn = dashboard?.goal?.notificationsEnabled ?? true
            if notificationsOn {
                let armed = await NudgeNotificationScheduler.shared.scheduleWeeklyNudge(
                    trigger: prediction.triggerTime,
                    message: prediction.suggestedMessage
                )
                statusNotice = armed
                    ? "Weekly alert armed for \(prediction.triggerTime.displaySchedule)."
                    : "Analysis updated. Enable notifications in Settings to receive alerts."
            } else {
                await NudgeNotificationScheduler.shared.cancelScheduledNudge()
                statusNotice = "Analysis updated (notifications paused in goal settings)."
            }
            await load()
        } catch let error as APIError {
            actionError = error.errorDescription
        } catch {
            actionError = error.localizedDescription
        }
    }

    func resolve(nudgeId: String, outcome: ResolveNudgeOutcome, actualSaved: Decimal? = nil) async {
        resolvingId = nudgeId
        actionError = nil
        defer { resolvingId = nil }

        do {
            _ = try await session.run {
                try await $0.resolveNudge(id: nudgeId, ResolveNudgeInput(outcome: outcome, actualSaved: actualSaved))
            }
            await load()
        } catch let error as APIError {
            actionError = error.errorDescription
        } catch {
            actionError = error.localizedDescription
        }
    }
}
