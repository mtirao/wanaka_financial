import SwiftUI
import PersonalFinancialKit

/// Coordinates top-level navigation and the investor-profile gate across all screens.
@MainActor @Observable
final class NavigationCoordinator {
    enum GateReason: Identifiable {
        case missing
        case expired(lastAssessedAt: String)

        var id: String {
            switch self {
            case .missing: "missing"
            case .expired: "expired"
            }
        }
    }

    var selection: AppSection = .overview
    var openAssessmentOnInvesting = false
    var gateReason: GateReason?

    func navigate(to section: AppSection, openAssessment: Bool = false) {
        selection = section
        if openAssessment {
            openAssessmentOnInvesting = true
        }
    }

    /// Runs `action` when the user may record information, or prompts to complete/review
    /// the investor profile first. Offline expense entry bypasses the client-side gate so
    /// the outbox can still queue locally (the server validates on sync).
    func requireInvestorProfile(
        session: SessionStore,
        allowOfflineBypass: Bool = false,
        action: @escaping () -> Void
    ) {
        if allowOfflineBypass && (!SyncService.shared.isOnline || session.isOfflineSession) {
            action()
            return
        }

        switch session.investorProfileStanding {
        case .missing:
            gateReason = .missing
        case .expired:
            if let updatedAt = session.investorProfile?.updatedAt {
                gateReason = .expired(lastAssessedAt: updatedAt)
            } else {
                gateReason = .missing
            }
        case .loading:
            Task {
                if let loaded = try? await session.refreshInvestorProfile() {
                    let standing = InvestorProfilePolicy.standing(of: loaded)
                    if standing == .expired {
                        gateReason = .expired(lastAssessedAt: loaded.updatedAt)
                    } else if standing == .missing {
                        gateReason = .missing
                    } else {
                        action()
                    }
                } else {
                    if session.investorProfileLoadFailed {
                        action()
                    } else {
                        gateReason = .missing
                    }
                }
            }
        case .unknown, .dueSoon, .current:
            action()
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case assets
    case debts
    case expenses
    case shopping
    case nudges
    case investing
    case profile

    var id: String { rawValue }

    /// Primary 5 sections shown in the compact iPhone tab bar (Shopping & Nudges are accessed from Expenses on iPhone).
    static let primaryCases: [AppSection] = [.overview, .assets, .debts, .expenses, .investing]

    /// All primary sections shown in the iPad / macOS sidebar.
    static let sidebarCases: [AppSection] = [.overview, .assets, .debts, .expenses, .shopping, .nudges, .investing]

    var title: String {
        switch self {
        case .overview: "Overview"
        case .assets: "Assets"
        case .debts: "Debts"
        case .expenses: "Expenses"
        case .shopping: "Shopping"
        case .nudges: "Nudges"
        case .investing: "Investing"
        case .profile: "Profile"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .assets: "building.columns"
        case .debts: "creditcard"
        case .expenses: "receipt"
        case .shopping: "cart"
        case .nudges: "bell.badge"
        case .investing: "chart.pie"
        case .profile: "person.crop.circle"
        }
    }
}

/// Banner shown above Overview, Assets, Debts, and Expenses while the investor profile
/// needs attention (missing, expired, or due within 30 days).
struct InvestorProfileBanner: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator

    var body: some View {
        let standing = session.investorProfileStanding
        if standing == .missing || standing == .expired || standing == .dueSoon {
            let urgent = standing != .dueSoon
            let color: Color = urgent ? .orange : .secondary
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: iconName(for: standing))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(urgent ? .orange : Color.brand)

                Text(message(for: standing))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(actionTitle(for: standing)) {
                    coordinator.navigate(to: .investing, openAssessment: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(urgent ? .orange : .brand)
                .controlSize(.small)
            }
            .padding(12)
            .background(
                (urgent ? Color.orange.opacity(0.12) : color.opacity(0.08)),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder((urgent ? Color.orange : Color.secondary).opacity(0.25), lineWidth: 1)
            }
        }
    }

    private func iconName(for standing: InvestorProfileStanding) -> String {
        switch standing {
        case .missing: "chart.pie"
        case .expired: "exclamationmark.shield"
        default: "calendar.badge.clock"
        }
    }

    private func message(for standing: InvestorProfileStanding) -> String {
        switch standing {
        case .missing:
            return "Complete your investor profile to start adding your assets, debts and expenses."
        case .expired:
            let due = session.investorProfile.map { InvestorProfilePolicy.formatReviewDate($0.reviewDueAt) } ?? ""
            return "Your investor profile’s yearly review was due on \(due). Review it to keep adding information."
        case .dueSoon:
            let due = session.investorProfile.map { InvestorProfilePolicy.formatReviewDate($0.reviewDueAt) } ?? ""
            return "Your investor profile’s yearly review is due on \(due)."
        default:
            return ""
        }
    }

    private func actionTitle(for standing: InvestorProfileStanding) -> String {
        switch standing {
        case .missing: "Take assessment"
        case .expired, .dueSoon: "Review now"
        default: ""
        }
    }
}
