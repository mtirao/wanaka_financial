import Foundation
import Testing
@testable import PersonalFinancialKit

@Suite struct HoldingValidationTests {
    let us = Locale(identifier: "en_US")
    let today = CalendarDay.date(from: "2026-12-06")!

    @Test func createAssetValidatesFields() throws {
        var draft = CreateAssetDraft(kind: .asset, currency: "USD")
        guard case .failure(let e1) = draft.validate(today: today, locale: us) else {
            Issue.record("expected failure"); return
        }
        #expect(e1.fields[.name] == "Give it a name")
        #expect(e1.fields[.value] == "Enter a value")

        draft.name = "Savings"
        draft.valueText = "-10"
        draft.valuedAt = CalendarDay.date(from: "2026-12-07")!
        guard case .failure(let e2) = draft.validate(today: today, locale: us) else {
            Issue.record("expected failure"); return
        }
        #expect(e2.fields[.value] == "Can’t be negative")
        #expect(e2.fields[.valuedAt] == "Date can’t be in the future")

        draft.valueText = "0"
        draft.valuedAt = today
        draft.notes = "   "
        let input = try draft.validate(today: today, locale: us).get()
        #expect(input == CreateAssetInput(
            kind: .asset,
            name: "Savings",
            category: .cash,
            currency: "USD",
            notes: nil,
            value: 0,
            valuedAt: "2026-12-06"
        ))
    }

    @Test func netWorthSlicesHistoryWithCarriedCutoffPoint() {
        let summary = NetWorthSummary(
            currency: "USD",
            asOf: "2026-12-01",
            totalAssets: 1200,
            totalLiabilities: 200,
            totalExpenses: 100,
            netWorth: 900,
            assetCount: 1,
            liabilityCount: 1,
            expenseCount: 2,
            byCategory: [],
            history: [
                NetWorthPoint(date: "2026-01-15", assets: 500, liabilities: 100, expenses: 25, netWorth: 375),
                NetWorthPoint(date: "2026-08-10", assets: 800, liabilities: 200, expenses: 50, netWorth: 550),
                NetWorthPoint(date: "2026-11-20", assets: 1200, liabilities: 200, expenses: 100, netWorth: 900),
            ],
            missingRates: [],
            fx: FxInfo(asOf: "2026-12-06", source: "test")
        )

        let threeMonths = summary.sliceHistory(range: .threeMonths, today: today)
        #expect(threeMonths.map(\.date) == ["2026-09-06", "2026-11-20"])
        #expect(threeMonths.first?.expenses == 50)
        #expect(threeMonths.first?.netWorth == 550)
        #expect(summary.sliceHistory(range: .all, today: today).count == 3)
    }
}

@Suite struct InvestorProfileTests {
    let us = Locale(identifier: "en_US")

    private func makeProfile(reviewDueAt: String, reviewRequired: Bool = false) -> InvestorProfile {
        InvestorProfile(
            capacity: FinancialCapacity(
                timeHorizonYears: 15,
                emergencyFundMonths: 6,
                investableAmount: 10_000,
                monthlyContribution: 500,
                currency: "USD"
            ),
            tolerance: RiskTolerance(
                experienceLevel: .intermediate,
                maxAcceptableLossPct: 20,
                marketDropReaction: .hold,
                esgPreference: true
            ),
            capacityScore: 96,
            toleranceScore: 60,
            riskScore: 60,
            riskTier: .growth,
            targetAllocation: AllocationTarget(equitiesPct: 75, fixedIncomePct: 15, alternativesPct: 5, cashPct: 5),
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-01-01T00:00:00Z",
            reviewDueAt: reviewDueAt,
            reviewRequired: reviewRequired
        )
    }

    @Test func policyStandings() {
        let now = InvestorProfilePolicy.parseTimestamp("2026-12-06T12:00:00Z")!
        #expect(InvestorProfilePolicy.standing(of: nil, now: now) == .missing)
        #expect(InvestorProfilePolicy.standing(of: makeProfile(reviewDueAt: "2027-06-01T00:00:00Z"), now: now) == .current)
        #expect(InvestorProfilePolicy.standing(of: makeProfile(reviewDueAt: "2026-12-20T00:00:00Z"), now: now) == .dueSoon)
        #expect(InvestorProfilePolicy.standing(of: makeProfile(reviewDueAt: "2026-12-01T00:00:00Z"), now: now) == .expired)
        #expect(InvestorProfilePolicy.standing(of: makeProfile(reviewDueAt: "2027-06-01T00:00:00Z", reviewRequired: true), now: now) == .expired)
    }

    @Test func assessmentDraftValidationAndPrefill() throws {
        var draft = AssessmentDraft(currency: "EUR")
        guard case .failure(let e1) = draft.validate(locale: us) else {
            Issue.record("expected failure"); return
        }
        #expect(e1.fields[.timeHorizonYears] == "Enter a number")
        #expect(e1.fields[.experienceLevel] == "Pick your experience")
        #expect(e1.fields[.marketDropReaction] == "Pick what you would do")

        draft.timeHorizonText = "10.5"
        draft.emergencyFundText = "6"
        draft.investableAmountText = "1000.123"
        draft.monthlyContributionText = "-1"
        draft.experienceLevel = .advanced
        draft.maxAcceptableLossText = "120"
        draft.marketDropReaction = .buyMore
        guard case .failure(let e2) = draft.validate(locale: us) else {
            Issue.record("expected failure"); return
        }
        #expect(e2.fields[.timeHorizonYears] == "Use a whole number")
        #expect(e2.fields[.investableAmount] == "Use at most 2 decimal places")
        #expect(e2.fields[.monthlyContribution] == "Can’t be negative")
        #expect(e2.fields[.maxAcceptableLossPct] == "At most 100 %")

        let profile = makeProfile(reviewDueAt: "2027-01-01T00:00:00Z")
        let prefilled = AssessmentDraft(profile: profile, locale: us)
        let valid = try prefilled.validate(locale: us).get()
        #expect(valid.capacity == profile.capacity)
        #expect(valid.tolerance == profile.tolerance)
    }
}

@Suite struct ProfileValidationTests {
    @Test func validatesProfileFields() throws {
        var draft = ProfileDraft(initialEmail: "invalid")
        guard case .failure(let e1) = draft.validate() else {
            Issue.record("expected failure"); return
        }
        #expect(e1.fields[.firstname] == "Enter your first name")
        #expect(e1.fields[.lastname] == "Enter your last name")
        #expect(e1.fields[.email] == "Enter a valid email address")

        draft.firstname = " Ana "
        draft.lastname = " Silva "
        draft.email = "ana@example.com"
        draft.cellphone = "abc"
        guard case .failure(let e2) = draft.validate() else {
            Issue.record("expected failure"); return
        }
        #expect(e2.fields[.cellphone] == "Use digits, spaces and + ( ) - only")

        draft.cellphone = "+1 555-0100"
        let profile = try draft.validate().get()
        #expect(profile.firstname == "Ana")
        #expect(profile.lastname == "Silva")
        #expect(Profile.initials(of: profile.fullName) == "AS")
    }
}

@Suite struct ExtendedBFFAPITests {
    let stub = Stub()
    var api: BFFAPI { stub.api }

    @Test func profileCrud() async throws {
        stub.respond { req in
            switch (req.httpMethod, req.url!.path) {
            case ("GET", "/api/profile"): (404, #"{"errorCode":"PROFILE_NOT_FOUND","errorMessage":"Not found"}"#)
            case ("POST", "/api/profile"): (204, "")
            case ("PUT", "/api/profile"): (204, "")
            default: (404, "{}")
            }
        }
        #expect(try await api.profile() == nil)
        let profile = Profile(firstname: "Ana", lastname: "Silva", email: "ana@example.com", cellphone: "+1 555", phone: "", gender: "Female", address: "1 Main", city: "NYC")
        try await api.createProfile(profile)
        try await api.updateProfile(profile)
        #expect(stub.requests.map(\.method) == ["GET", "POST", "PUT"])
    }

    @Test func assetsValuationsAndNetWorthRoundTrip() async throws {
        let assetJson = #"{"id":"a1","kind":"asset","name":"Savings","category":"bank_account","currency":"USD","notes":null,"currentValue":1250.5,"currentValueDate":"2026-12-01","previousValue":1000,"createdAt":"2026-12-01T10:00:00Z","updatedAt":"2026-12-01T10:00:00Z"}"#
        let valJson = #"{"id":"v1","assetId":"a1","value":1250.5,"valuedAt":"2026-12-01","note":"Monthly","createdAt":"2026-12-01T10:00:00Z"}"#
        let nwJson = #"{"currency":"USD","asOf":"2026-12-01","totalAssets":1250.5,"totalLiabilities":250,"totalExpenses":125.25,"netWorth":875.25,"assetCount":1,"liabilityCount":1,"expenseCount":2,"byCategory":[{"kind":"asset","category":"bank_account","value":1250.5,"count":1}],"history":[{"date":"2026-12-01","assets":1250.5,"liabilities":250,"expenses":125.25,"netWorth":875.25}],"missingRates":[],"fx":{"asOf":"2026-12-06","source":"test"}}"#

        stub.respond { req in
            switch (req.httpMethod, req.url!.path) {
            case ("GET", "/api/net-worth"): (200, nwJson)
            case ("GET", "/api/assets"): (200, "[\(assetJson)]")
            case ("POST", "/api/assets"): (201, assetJson)
            case ("PUT", "/api/assets/a1"): (200, assetJson)
            case ("DELETE", "/api/assets/a1"): (204, "")
            case ("GET", "/api/assets/a1/valuations"): (200, "[\(valJson)]")
            case ("POST", "/api/assets/a1/valuations"): (201, valJson)
            case ("DELETE", "/api/assets/a1/valuations/v1"): (204, "")
            default: (404, "{}")
            }
        }

        let nw = try await api.netWorth(currency: "USD")
        #expect(nw.totalExpenses == Decimal(string: "125.25"))
        #expect(nw.expenseCount == 2)
        #expect(nw.netWorth == Decimal(string: "875.25"))
        #expect(nw.history.first?.expenses == Decimal(string: "125.25"))
        #expect(nw.byCategory.first?.category == .bankAccount)

        let list = try await api.assets(kind: .asset)
        #expect(list.first?.currentValue == Decimal(string: "1250.5"))
        let created = try await api.createAsset(CreateAssetInput(kind: .asset, name: "Savings", category: .bankAccount, currency: "USD", notes: nil, value: Decimal(string: "1250.5")!, valuedAt: "2026-12-01"))
        #expect(created.id == "a1")
        _ = try await api.updateAsset(id: "a1", UpdateAssetInput(name: "Savings", category: .bankAccount, notes: nil))
        let vals = try await api.valuations(assetId: "a1")
        #expect(vals.first?.value == Decimal(string: "1250.5"))
        _ = try await api.addValuation(assetId: "a1", CreateValuationInput(value: Decimal(string: "1250.5")!, valuedAt: "2026-12-01", note: "Monthly"))
        try await api.deleteValuation(assetId: "a1", valuationId: "v1")
        try await api.deleteAsset(id: "a1")
    }

    @Test func investorProfileRoundTrip() async throws {
        let ipJson = #"{"capacity":{"timeHorizonYears":15,"emergencyFundMonths":6,"investableAmount":10000,"monthlyContribution":500,"currency":"USD"},"tolerance":{"experienceLevel":"intermediate","maxAcceptableLossPct":20,"marketDropReaction":"hold","esgPreference":true},"capacityScore":96,"toleranceScore":60,"riskScore":60,"riskTier":"growth","targetAllocation":{"equitiesPct":75,"fixedIncomePct":15,"alternativesPct":5,"cashPct":5},"createdAt":"2026-12-01T10:00:00Z","updatedAt":"2026-12-01T10:00:00Z","reviewDueAt":"2027-12-01T10:00:00Z","reviewRequired":false}"#
        stub.respond { req in
            switch (req.httpMethod, req.url!.path) {
            case ("GET", "/api/investor-profile"): (200, ipJson)
            case ("PUT", "/api/investor-profile"): (200, ipJson)
            default: (404, "{}")
            }
        }
        let fetched = try await api.investorProfile()
        #expect(fetched?.riskTier == .growth)
        #expect(fetched?.targetAllocation.equitiesPct == 75)

        let assessed = try await api.assessInvestorProfile(AssessmentInput(capacity: fetched!.capacity, tolerance: fetched!.tolerance))
        #expect(assessed.riskScore == 60)
    }

    @Test func nudgesRoundTrip() async throws {
        let goalJson = #"{"goalName":"Trip to Japan","targetAmount":3000,"currentAmount":450,"rescuedCashTotal":75,"currency":"USD","targetCategories":["dining","shopping"],"notificationsEnabled":true,"progressPct":15,"createdAt":"2026-12-01T10:00:00Z","updatedAt":"2026-12-01T10:00:00Z"}"#
        let logJson = #"{"id":"n1","criticalDay":"Friday","criticalCategory":"dining","criticalHour":20,"triggerTime":{"day":"Friday","hour":19,"minute":30},"vulnerabilityScore":0.92,"nudgeMessage":"Skip dining!","estimatedSaved":40,"currency":"USD","outcome":"pending","actualSaved":null,"createdAt":"2026-12-06T10:00:00Z","resolvedAt":null}"#
        let resolvedLogJson = #"{"id":"n1","criticalDay":"Friday","criticalCategory":"dining","criticalHour":20,"triggerTime":{"day":"Friday","hour":19,"minute":30},"vulnerabilityScore":0.92,"nudgeMessage":"Skip dining!","estimatedSaved":40,"currency":"USD","outcome":"avoided","actualSaved":45,"createdAt":"2026-12-06T10:00:00Z","resolvedAt":"2026-12-06T12:00:00Z"}"#
        let dashJson = #"{"goal":\#(goalJson),"stats":{"totalNudges":1,"pendingCount":1,"avoidedCount":0,"spentCount":0,"dismissedCount":0,"avoidanceRatePct":0,"rescuedCashTotal":75,"currency":"USD"},"recentNudges":[\#(logJson)]}"#
        let predJson = #"{"loggedNudgeId":"n1","calculatedAt":"2026-12-06T10:00:00Z","currency":"USD","analyzedExpensesCount":12,"criticalDay":"Friday","criticalCategory":"dining","averageCriticalHour":20,"vulnerabilityScore":0.92,"estimatedSavings":40,"triggerTime":{"day":"Friday","hour":19,"minute":30},"suggestedMessage":"Skip dining!","topClusters":[{"day":"Friday","category":"dining","hour":20,"transactionCount":3,"totalSpent":120,"averageSpent":40,"vulnerabilityScore":0.92}],"missingRates":[]}"#

        stub.respond { req in
            switch (req.httpMethod, req.url!.path) {
            case ("GET", "/api/nudges"): (200, dashJson)
            case ("PUT", "/api/nudges/goal"): (200, goalJson)
            case ("POST", "/api/nudges/analyze"): (200, predJson)
            case ("GET", "/api/nudges/history"): (200, "[\(logJson)]")
            case ("POST", "/api/nudges/n1/resolve"): (200, resolvedLogJson)
            default: (404, "{}")
            }
        }

        let dash = try await api.nudgeDashboard()
        #expect(dash.goal?.goalName == "Trip to Japan")
        #expect(dash.stats.rescuedCashTotal == 75)
        #expect(dash.recentNudges.first?.outcome == .pending)

        let savedGoal = try await api.saveNudgeGoal(UpsertNudgeGoalInput(goalName: "Trip to Japan", targetAmount: 3000, currentAmount: 450, currency: "USD", targetCategories: [.dining, .shopping]))
        #expect(savedGoal.progressPct == 15)

        let pred = try await api.analyzeNudges(tzOffsetMinutes: 60, lookbackDays: 90)
        #expect(pred.criticalDay == "Friday")
        #expect(pred.triggerTime == NudgeTriggerTime(day: "Friday", hour: 19, minute: 30))

        let history = try await api.nudgeHistory(limit: 10)
        #expect(history.count == 1)

        let resolved = try await api.resolveNudge(id: "n1", ResolveNudgeInput(outcome: .avoided, actualSaved: 45))
        #expect(resolved.outcome == .avoided)
        #expect(resolved.actualSaved == 45)
    }
}
