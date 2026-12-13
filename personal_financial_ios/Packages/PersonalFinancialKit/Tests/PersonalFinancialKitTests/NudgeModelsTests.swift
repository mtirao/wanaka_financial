import Foundation
import Testing
@testable import PersonalFinancialKit

@Suite("Nudge models & drafts")
struct NudgeModelsTests {
    @Test("Maps weekday names to Apple Calendar weekday integers (Sunday = 1 .. Saturday = 7)")
    func weekdayMapping() {
        #expect(NudgeTriggerTime(day: "Sunday", hour: 23, minute: 30).calendarWeekday == 1)
        #expect(NudgeTriggerTime(day: "Monday", hour: 8, minute: 30).calendarWeekday == 2)
        #expect(NudgeTriggerTime(day: "Friday", hour: 19, minute: 30).calendarWeekday == 6)
        #expect(NudgeTriggerTime(day: "Saturday", hour: 12, minute: 30).calendarWeekday == 7)
        #expect(NudgeTriggerTime(day: "Friday", hour: 9, minute: 5).displaySchedule == "Friday at 09:05")
    }

    @Test("Validates NudgeGoalDraft fields and preserves category order")
    func goalDraftValidation() {
        let valid = NudgeGoalDraft(
            goalName: "Trip to Japan",
            targetText: "3000",
            currentText: "450.50",
            currency: "USD",
            targetCategories: [.shopping, .dining],
            notificationsEnabled: true
        )
        switch valid.validate(locale: Locale(identifier: "en_US_POSIX")) {
        case .success(let input):
            #expect(input.goalName == "Trip to Japan")
            #expect(input.targetAmount == 3000)
            #expect(input.currentAmount == Decimal(string: "450.50"))
            #expect(input.targetCategories == [.dining, .shopping])
        case .failure(let err):
            Issue.record("Expected valid draft, got \(err)")
        }

        let invalid = NudgeGoalDraft(
            goalName: "   ",
            targetText: "0",
            currentText: "-10",
            currency: "USD",
            targetCategories: [],
            notificationsEnabled: false
        )
        switch invalid.validate(locale: Locale(identifier: "en_US_POSIX")) {
        case .success:
            Issue.record("Expected invalid draft to fail")
        case .failure(let err):
            #expect(err.fields[.goalName] != nil)
            #expect(err.fields[.targetAmount] != nil)
            #expect(err.fields[.currentAmount] != nil)
            #expect(err.fields[.targetCategories] != nil)
        }
    }

    @Test("ExpenseDraft formats and parses HH:MM spentTime")
    func expenseTimeRoundTrip() {
        let calendar = Calendar(identifier: .gregorian)
        let parsed = ExpenseDraft.parseTime("20:45", calendar: calendar)
        #expect(parsed != nil)
        if let parsed {
            #expect(ExpenseDraft.formatTime(parsed, calendar: calendar) == "20:45")
        }
        #expect(ExpenseDraft.parseTime("25:00", calendar: calendar) == nil)
    }
}
