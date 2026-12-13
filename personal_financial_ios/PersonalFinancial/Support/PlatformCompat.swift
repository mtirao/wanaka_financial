import SwiftUI

/// iPhone/iPad-only view modifiers, as no-ops (or the closest equivalent) on macOS, so the
/// same views build for every destination of the multiplatform target.
enum KeyboardKind { case url, email, decimal, number }

extension View {
    /// The software keyboard to show (iOS / iPadOS).
    @ViewBuilder func keyboard(_ kind: KeyboardKind) -> some View {
        #if os(iOS)
        switch kind {
        case .url: keyboardType(.URL)
        case .email: keyboardType(.emailAddress)
        case .decimal: keyboardType(.decimalPad)
        case .number: keyboardType(.numberPad)
        }
        #else
        self
        #endif
    }

    /// No automatic capitalization (iOS / iPadOS; macOS fields don't capitalize).
    @ViewBuilder func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// Small navigation-bar title (iOS / iPadOS; macOS shows the title in the window/sheet).
    @ViewBuilder func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// Inset grouped list on iOS / iPadOS, inset list on macOS.
    @ViewBuilder func insetGroupedList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }
}

extension ToolbarItemPlacement {
    /// Top trailing on iOS / iPadOS, the window toolbar's primary position on macOS.
    static var trailingAction: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}

extension Color {
    /// Secondary grouped/control surface (`UIColor.secondarySystemBackground` on iOS, `NSColor.controlBackgroundColor` on macOS).
    static var secondarySystemBackground: Color {
        #if os(iOS)
        Color(.secondarySystemBackground)
        #else
        Color(.controlBackgroundColor)
        #endif
    }
}
