import SwiftUI
import PersonalFinancialKit

// MARK: - Shared Sheet Design System
//
// Unified sheet chrome used across Shopping, Holdings, Expenses, Nudges,
// Investor Profile, and Account/Profile sheets (iOS, iPadOS, and macOS).

struct SheetIntroHeader: View {
    let symbol: String
    var tint: Color = .brand
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        }
    }
}

struct SheetIdentityCard<Trailing: View>: View {
    let symbol: String
    var tint: Color = .brand
    let title: String
    let subtitle: String
    @ViewBuilder let trailing: () -> Trailing

    init(
        symbol: String,
        tint: Color = .brand,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.symbol = symbol
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            trailing()
        }
        .padding(14)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        }
    }
}

struct SheetField<Content: View>: View {
    let label: String
    var trailing: String? = nil
    let error: String?
    @ViewBuilder let content: () -> Content

    init(
        _ label: String,
        trailing: String? = nil,
        error: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.label = label
        self.trailing = trailing
        self.error = error
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                if let trailing {
                    Spacer()
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 46)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(error == nil ? Color.primary.opacity(0.05) : Color.red.opacity(0.65), lineWidth: 1)
                }

            if let error {
                SheetFieldErrorText(error)
            }
        }
    }
}

struct SheetCurrencyPicker: View {
    @Binding var currency: String
    var accessibilityId: String? = nil

    var body: some View {
        Menu {
            Picker("Currency", selection: $currency) {
                ForEach(supportedCurrencies, id: \.self) { code in
                    Text(code).tag(code)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(currency)
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Currency, \(currency)")
        .modifier(OptionalAccessibilityId(id: accessibilityId))
    }
}

struct SheetBottomActionBar: View {
    let title: String
    let savingTitle: String
    let isSaving: Bool
    var isDisabled: Bool = false
    var accessibilityId: String? = nil
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            Button(action: action) {
                if isSaving {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text(savingTitle)
                    }
                } else {
                    Text(title)
                }
            }
            .buttonStyle(BrandButtonStyle())
            .disabled(isSaving || isDisabled)
            .modifier(OptionalAccessibilityId(id: accessibilityId))
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(.bar)
    }
}

struct SheetFieldErrorText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(.red)
    }
}

private struct OptionalAccessibilityId: ViewModifier {
    let id: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

// Backwards-compatible aliases used across Shopping sheets
typealias ShoppingSheetIntroHeader = SheetIntroHeader
typealias ShoppingSheetIdentityCard = SheetIdentityCard
typealias ShoppingSheetField = SheetField
typealias ShoppingCurrencyMenuPicker = SheetCurrencyPicker
typealias ShoppingSheetBottomActionBar = SheetBottomActionBar
typealias ShoppingFieldErrorText = SheetFieldErrorText
