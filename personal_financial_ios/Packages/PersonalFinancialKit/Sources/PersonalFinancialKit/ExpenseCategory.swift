/// Expense categories — same keys, order and labels as the React app
/// (`features/expenses/categories.ts`) and wanaka_financial.
public enum ExpenseCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case groceries, dining, transportation, entertainment, fitness, housing
    case utilities, health, shopping, education, travel, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .groceries: "Supermarket"
        case .dining: "Eating out"
        case .transportation: "Transportation"
        case .entertainment: "Entertainment"
        case .fitness: "Gym & sports"
        case .housing: "Rent & home"
        case .utilities: "Bills & utilities"
        case .health: "Health"
        case .shopping: "Shopping"
        case .education: "Education"
        case .travel: "Travel"
        case .other: "Other"
        }
    }

    /// SF Symbol shown in chips, rows and the breakdown.
    public var symbol: String {
        switch self {
        case .groceries: "cart"
        case .dining: "fork.knife"
        case .transportation: "bus"
        case .entertainment: "ticket"
        case .fitness: "dumbbell"
        case .housing: "house"
        case .utilities: "bolt"
        case .health: "heart"
        case .shopping: "bag"
        case .education: "graduationcap"
        case .travel: "airplane"
        case .other: "shippingbox"
        }
    }
}
