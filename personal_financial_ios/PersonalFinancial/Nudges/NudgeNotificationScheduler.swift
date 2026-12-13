import Foundation
import Observation
import UserNotifications
import PersonalFinancialKit

/// Manages the native weekly preventive nudge notification via `UNUserNotificationCenter`
/// (iOS 17+ and macOS 14+). Cancels prior nudge requests before scheduling so alerts never stack.
@Observable
@MainActor
final class NudgeNotificationScheduler {
    static let shared = NudgeNotificationScheduler()

    static let requestIdentifier = "com.mtirao.PersonalFinancial.weeklyNudge"
    static let categoryIdentifier = "com.mtirao.PersonalFinancial.nudgeCategory"

    enum Status: Equatable {
        case unknown
        case notScheduled
        case permissionDenied
        case armed(schedule: String, nextFireDate: Date?)
    }

    private(set) var status: Status = .unknown

    private init() {
        registerCategory()
    }

    private func registerCategory() {
        let skipAction = UNNotificationAction(
            identifier: "NUDGE_SKIPPED",
            title: "I skipped it!",
            options: [.foreground]
        )
        let dismissAction = UNNotificationAction(
            identifier: "NUDGE_DISMISS",
            title: "Dismiss",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [skipAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    func refreshStatus() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .denied {
            status = .permissionDenied
            return
        }

        let requests = await center.pendingNotificationRequests()
        if let req = requests.first(where: { $0.identifier == Self.requestIdentifier }),
           let trigger = req.trigger as? UNCalendarNotificationTrigger {
            let schedule = req.content.userInfo["schedule"] as? String ?? "Weekly"
            status = .armed(schedule: schedule, nextFireDate: trigger.nextTriggerDate())
        } else {
            status = .notScheduled
        }
    }

    /// Requests permission if needed and schedules (or replaces) the weekly recurring nudge.
    @discardableResult
    func scheduleWeeklyNudge(trigger: NudgeTriggerTime, message: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        var granted = settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
        #if os(iOS)
        granted = granted || settings.authorizationStatus == .ephemeral
        #endif

        if settings.authorizationStatus == .notDetermined {
            granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }

        guard granted else {
            status = .permissionDenied
            return false
        }

        guard let weekday = trigger.calendarWeekday else { return false }

        // Deduplicate: clear any previous weekly nudge before arming the new window.
        center.removePendingNotificationRequests(withIdentifiers: [Self.requestIdentifier])

        let content = UNMutableNotificationContent()
        content.title = "Spending Nudge"
        content.body = message
        content.sound = .default
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["schedule": trigger.displaySchedule]

        var components = DateComponents()
        components.weekday = weekday
        components.hour = trigger.hour
        components.minute = trigger.minute

        let calTrigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.requestIdentifier,
            content: content,
            trigger: calTrigger
        )

        do {
            try await center.add(request)
            status = .armed(schedule: trigger.displaySchedule, nextFireDate: calTrigger.nextTriggerDate())
            return true
        } catch {
            await refreshStatus()
            return false
        }
    }

    func cancelScheduledNudge() async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.requestIdentifier])
        await refreshStatus()
    }
}
