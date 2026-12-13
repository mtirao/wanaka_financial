import SwiftUI
import PersonalFinancialKit

/// Adaptive multiplatform shell for signed-in users:
/// - iPhone (compact): 5-tab bar (Overview, Assets, Debts, Expenses, Investing) + Profile via AccountMenu.
/// - iPad (regular) & macOS: `NavigationSplitView` sidebar with all 6 sections.
struct MainShellView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var coordinator = NavigationCoordinator()
    @State private var quickActions = QuickActionCenter.shared

    @State private var overviewModel: OverviewModel
    @State private var assetsModel: HoldingsModel
    @State private var debtsModel: HoldingsModel
    @State private var expensesModel: ExpensesModel
    @State private var shoppingModel: ShoppingModel
    @State private var nudgesModel: NudgesModel

    init(session: SessionStore) {
        _overviewModel = State(initialValue: OverviewModel(session: session))
        _assetsModel = State(initialValue: HoldingsModel(kind: .asset, session: session))
        _debtsModel = State(initialValue: HoldingsModel(kind: .liability, session: session))
        _expensesModel = State(initialValue: ExpensesModel(session: session))
        _shoppingModel = State(initialValue: ShoppingModel(session: session))
        _nudgesModel = State(initialValue: NudgesModel(session: session))
    }

    private var usesSidebar: Bool {
        #if os(macOS)
        return true
        #else
        return horizontalSizeClass == .regular
        #endif
    }

    var body: some View {
        Group {
            if usesSidebar {
                sidebarShell
            } else {
                tabShell
            }
        }
        .environment(coordinator)
        .onChange(of: quickActions.pending) { handleQuickAction() }
        .onAppear(perform: handleQuickAction)
        .alert(
            gateTitle,
            isPresented: Binding(
                get: { coordinator.gateReason != nil },
                set: { if !$0 { coordinator.gateReason = nil } }
            ),
            presenting: coordinator.gateReason
        ) { reason in
            Button("Not now", role: .cancel) {
                coordinator.gateReason = nil
            }
            Button(gateActionTitle(for: reason)) {
                coordinator.gateReason = nil
                coordinator.navigate(to: .investing, openAssessment: true)
            }
        } message: { reason in
            Text(gateMessage(for: reason))
        }
    }

    private var tabShell: some View {
        TabView(selection: $coordinator.selection) {
            ForEach(AppSection.primaryCases) { section in
                NavigationStack {
                    destination(for: section)
                }
                .tabItem {
                    Label(section.title, systemImage: section.symbol)
                }
                .tag(section)
            }
        }
        .tint(.brand)
    }

    private var sidebarShell: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                Section("Personal Financial") {
                    ForEach(AppSection.sidebarCases) { section in
                        Label(section.title, systemImage: section.symbol)
                            .tag(section)
                    }
                }
                Section("Account") {
                    Label(AppSection.profile.title, systemImage: AppSection.profile.symbol)
                        .tag(AppSection.profile)
                }
            }
            .navigationTitle("Expenses")
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 260)
        } detail: {
            NavigationStack {
                destination(for: coordinator.selection)
            }
            .navigationSplitViewColumnWidth(min: 680, ideal: 880)
        }
        .tint(.brand)
    }

    private var sidebarSelection: Binding<AppSection?> {
        Binding(
            get: { coordinator.selection },
            set: { if let next = $0 { coordinator.selection = next } }
        )
    }

    @ViewBuilder
    private func destination(for section: AppSection) -> some View {
        switch section {
        case .overview:
            OverviewView(model: overviewModel)
        case .assets:
            HoldingsView(model: assetsModel)
        case .debts:
            HoldingsView(model: debtsModel)
        case .expenses:
            ExpensesView(model: expensesModel, shoppingModel: shoppingModel, nudgesModel: nudgesModel)
        case .shopping:
            ShoppingView(model: shoppingModel)
        case .nudges:
            NudgesView(model: nudgesModel)
        case .investing:
            InvestorProfileView()
        case .profile:
            ProfileView()
        }
    }

    private func handleQuickAction() {
        if quickActions.pending == .addExpense {
            coordinator.selection = .expenses
        }
    }

    private var gateTitle: String {
        switch coordinator.gateReason {
        case .expired: "Time to review your investor profile"
        case .missing, nil: "Complete your investor profile first"
        }
    }

    private func gateActionTitle(for reason: NavigationCoordinator.GateReason) -> String {
        switch reason {
        case .expired: "Review it now"
        case .missing: "Take the assessment"
        }
    }

    private func gateMessage(for reason: NavigationCoordinator.GateReason) -> String {
        switch reason {
        case .expired(let lastAssessedAt):
            let date = InvestorProfilePolicy.formatReviewDate(lastAssessedAt)
            return "Your last assessment was on \(date), more than a year ago. Your investor profile is reviewed once a year: retake the assessment to keep adding information."
        case .missing:
            return "Your investor profile comes first: answer eight quick questions about your finances and your comfort with risk before adding assets, debts or expenses."
        }
    }
}
