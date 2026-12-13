import AppIntents
import Foundation
import PersonalFinancialKit

/// "Add expense": opens the app on the add sheet (Siri, Spotlight, Shortcuts, Action button).
struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add expense"
    static let description = IntentDescription("Opens Expenses ready to enter a new expense.")
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        QuickActionCenter.shared.pending = .addExpense
        return .result()
    }
}

/// "Log expense": records an expense without opening the app — today, in the last
/// used (or base) currency. Without a connection it is kept on the iPhone and synced later.
struct LogExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log expense"
    static let description = IntentDescription("Records an expense for today without opening the app. Without a connection it's saved on this iPhone and synced later.")

    @Parameter(title: "Amount", requestValueDialog: "How much did you spend?")
    var amount: Double

    @Parameter(title: "Category", default: .groceries, requestValueDialog: "What was it for?")
    var category: IntentCategory

    @Parameter(title: "Description")
    var note: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) for \(\.$category)") { \.$note }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let outcome = try await QuickLogger.log(amount: amount, category: category.expenseCategory, description: note)
        let money = outcome.input.amount.formatted(.currency(code: outcome.input.currency))
        let what = outcome.input.category.label
        return .result(dialog: outcome.offline
            ? "Saved \(money) for \(what) on this iPhone. It will sync when you're back online."
            : "Logged \(money) for \(what).")
    }
}

/// Phrases for Siri and the Shortcuts app (each must name the app).
struct ExpenseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogExpenseIntent(), phrases: [
            "Log an expense in \(.applicationName)",
            "Log a \(\.$category) expense in \(.applicationName)",
            "Record a purchase in \(.applicationName)",
        ], shortTitle: "Log expense", systemImageName: "plus.circle")
        AppShortcut(intent: AddExpenseIntent(), phrases: [
            "Add an expense in \(.applicationName)",
            "New expense in \(.applicationName)",
        ], shortTitle: "Add expense", systemImageName: "square.and.pencil")
    }
}

/// The expense categories for Siri / Shortcuts.
enum IntentCategory: String, AppEnum {
    case groceries, dining, transportation, entertainment, fitness, housing
    case utilities, health, shopping, education, travel, other

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category"

    // Must be a literal for the App Intents metadata (same labels/symbols as ExpenseCategory).
    static let caseDisplayRepresentations: [IntentCategory: DisplayRepresentation] = [
        .groceries: DisplayRepresentation(title: "Supermarket", image: .init(systemName: "cart")),
        .dining: DisplayRepresentation(title: "Eating out", image: .init(systemName: "fork.knife")),
        .transportation: DisplayRepresentation(title: "Transportation", image: .init(systemName: "bus")),
        .entertainment: DisplayRepresentation(title: "Entertainment", image: .init(systemName: "ticket")),
        .fitness: DisplayRepresentation(title: "Gym & sports", image: .init(systemName: "dumbbell")),
        .housing: DisplayRepresentation(title: "Rent & home", image: .init(systemName: "house")),
        .utilities: DisplayRepresentation(title: "Bills & utilities", image: .init(systemName: "bolt")),
        .health: DisplayRepresentation(title: "Health", image: .init(systemName: "heart")),
        .shopping: DisplayRepresentation(title: "Shopping", image: .init(systemName: "bag")),
        .education: DisplayRepresentation(title: "Education", image: .init(systemName: "graduationcap")),
        .travel: DisplayRepresentation(title: "Travel", image: .init(systemName: "airplane")),
        .other: DisplayRepresentation(title: "Other", image: .init(systemName: "shippingbox")),
    ]

    var expenseCategory: ExpenseCategory { ExpenseCategory(rawValue: rawValue) ?? .other }
}

struct IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

/// Creates an expense from an intent: online straight to the BFF, offline into the outbox.
@MainActor
enum QuickLogger {
    struct Outcome { let input: ExpenseInput; let offline: Bool }

    static func log(amount: Double, category: ExpenseCategory, description: String?) async throws -> Outcome {
        guard let user = SessionCache.user else {
            throw IntentFailure(message: "Open Expenses and sign in first.")
        }
        var value = Decimal(amount)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        guard rounded > 0, rounded <= 1_000_000_000_000 else {
            throw IntentFailure(message: "The amount must be more than 0.")
        }
        let text = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = ExpenseInput(date: CalendarDay.today(), amount: rounded, currency: SessionCache.quickLogCurrency,
                                 category: category, description: (text?.isEmpty ?? true) ? nil : String(text!.prefix(120)))

        let api = BFFAPI(client: APIClient(baseURL: AppConfig.serverURL))
        do {
            _ = try await api.createExpense(input)
            NotificationCenter.default.post(name: .expensesDidChange, object: nil)
            return Outcome(input: input, offline: false)
        } catch let error as APIError where error.isNetworkFailure {
            await SyncService.shared.outbox.add(input, userId: user.id)
            await SyncService.shared.refresh()
            return Outcome(input: input, offline: true)
        } catch let error as APIError where error.isUnauthorized {
            throw IntentFailure(message: "Your session has expired. Open Expenses and sign in again.")
        } catch let error as APIError {
            throw IntentFailure(message: error.errorDescription ?? error.message)
        }
    }
}
