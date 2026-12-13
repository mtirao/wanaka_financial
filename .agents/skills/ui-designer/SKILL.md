---
name: ui-designer
description: Design system, visual tokens, SwiftUI component patterns, multiplatform layout rules, charts, and UX conventions for Personal Financial (iOS 17+, iPadOS, macOS 14+ in personal_financial_ios/). Use when designing, building, or updating any SwiftUI screen, sheet, card, badge, chart, or UI component in this project.
---

# Personal Financial — UI Designer Skill

Use this skill whenever creating or modifying SwiftUI views in **Personal Financial** (`personal_financial_ios/`, display name **Expenses**). It captures the app's exact color tokens, typography, spacing, reusable components, multiplatform rules, and screen/sheet blueprints so new UI matches the existing app immediately.

---

## 1. Design Philosophy

- **Native Apple-first financial clarity**: Use standard SwiftUI `List` (`.insetGroupedList()`), `NavigationStack`, `NavigationSplitView`, `ContentUnavailableView`, and system materials (`.bar`, `.thinMaterial`, `.regularMaterial`) rather than heavy custom chrome.
- **Calm hierarchy with brand energy**: Neutral system backgrounds let emerald (`Color.brand`) and sky (`Color.brandSky`) highlights draw attention to primary CTAs, charts, progress bars, and positive outcomes.
- **Scannable numbers**: Every currency amount, percentage, count, and score uses `.monospacedDigit()`; hero totals use rounded display typography and `.contentTransition(.numericText())`.
- **Thumb-first quick entry on mobile**: Primary actions sit within thumb reach (pinned `.safeAreaInset(edge: .bottom)` bars on sheets, floating bottom CTA on `ExpensesView`), with immediate focus and minimal taps.
- **Single multiplatform codebase**: Every view must compile and feel native on **iPhone (portrait)**, **iPad (all orientations)**, and **macOS 14+ (AppKit)** using `PlatformCompat.swift`.

---

## 2. Color Tokens & Semantic Usage

Defined in `personal_financial_ios/PersonalFinancial/Support/Theme.swift`, `personal_financial_ios/PersonalFinancial/Support/PlatformCompat.swift`, and `personal_financial_ios/PersonalFinancial/Resources/Assets.xcassets/AccentColor.colorset`.

### Brand & Accent

| Token | Value | Usage |
|---|---|---|
| `Color.brand` | `#059669` (`rgb(5, 150, 105)`) | Primary tint, chart line/bars, progress fill, selected tile border/text, positive badges |
| `Color.brandSky` | `#0EA5E9` (`rgb(14, 165, 233)`) | Secondary brand accent (nudges/alerts highlights, gradient end stop) |
| `.brandGradient` | `LinearGradient` `#10B981` → `#0EA5E9` (`.topLeading` → `.bottomTrailing`) | `BrandButtonStyle`, `AccountMenu` avatar, `ProfileView` avatar, `LoginView` app badge |
| `AccentColor` | Light `#059669` / Dark `#10B981` | App accent; `.tint(.brand)` is also applied at `RootView()` and `MainShellView` |

### Surfaces & Borders

| Token / Pattern | Value | Usage |
|---|---|---|
| `Color.secondarySystemBackground` | iOS: `.secondarySystemBackground` · macOS: `.controlBackgroundColor` | Text fields, category grid tiles, sheet summary cards, capsules |
| `Color(.secondarySystemFill)` | System fill | `CategoryIcon` / `AssetCategoryIcon` containers, progress tracks, currency pills, neutral badges |
| Grouped card surface (custom cards in `List`) | iOS: `Color(.secondarySystemGroupedBackground)` · macOS: `Color(.controlBackgroundColor)` | KPI cards (`NudgesView`), quick-link rows (`ExpensesView`) |
| Subtle card border | `Color.primary.opacity(0.06)` (or `accent.opacity(0.2)`), `1pt` | Card definition over grouped backgrounds |
| Dashed placeholder border | `.strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 5])).foregroundStyle(.secondary.opacity(0.28–0.35))` | Empty chart states & idle predictive card |

### Semantic Status Colors

| State | Foreground | Background / Border | Example |
|---|---|---|---|
| **Positive / Good** | `Color.brand` (or `Color.green` when lower spending is good) | `.opacity(0.12)`–`0.15` capsule | `ChangeBadge` gains, rescued cash, `"Current"` pill, `"Logged"` |
| **Negative / Error / Destructive** | `Color.red` | `.red.opacity(0.10)`–`0.12` (banner/pill), `.red.opacity(0.65)`–`0.70` (field stroke) | `ErrorBanner`, `FieldErrorText`, spending up, delete actions |
| **Warning / Offline / Pending** | `Color.orange` | `.orange.opacity(0.12)`–`0.15` | Offline banner, missing FX rates, pending sync, pending nudge, expired review |
| **Neutral / Muted** | `.secondary` / `.tertiary` | `Color(.secondarySystemFill)` | Zero delta, dismissed pills, secondary metadata |

---

## 3. Typography & Formatting

### Type Scale

| Role | Font Modifier | Extra Modifiers |
|---|---|---|
| **Hero KPI (Overview, Holdings, Asset Detail)** | `.font(.system(.largeTitle, design: .rounded, weight: .bold))` | `.monospacedDigit()`, `.contentTransition(.numericText())` |
| **Month Summary Total** | `.font(.system(size: 34, weight: .semibold, design: .rounded))` | `.monospacedDigit()`, `.contentTransition(.numericText())` |
| **Sheet Primary Amount Input** | `.font(.system(size: 38...44, weight: .semibold, design: .rounded))` | `.monospacedDigit()`, `.textFieldStyle(.plain)` |
| **Compact KPI Card Value** | `.font(.system(.title3, design: .rounded, weight: .bold))` | `.monospacedDigit()`, `.lineLimit(1)`, `.minimumScaleFactor(0.7)` |
| **Auth Screen Heading** | `.font(.largeTitle.bold())` | — |
| **Section / Card Title** | `.font(.headline)` or `.font(.title3.weight(.semibold))` | — |
| **List Row Title / Trailing Value** | Title: `.font(.body.weight(.medium))` · Value: `.font(.body.weight(.semibold))` | `.monospacedDigit()` on value |
| **Field Label / Subtitle / Sub-row** | `.font(.subheadline.weight(.medium))` or `.font(.subheadline)` | `.foregroundStyle(.secondary)` |
| **KPI Eyebrow** | `.font(.caption2.weight(.semibold)).tracking(0.4)` | `.uppercased()`, `.foregroundStyle(.secondary)` |
| **Pills / Category Tile Labels** | `.font(.caption.weight(.medium))` or `.font(.caption2.weight(.semibold))` | `.monospacedDigit()` for numeric pills |
| **FX / Guidance Footnotes** | `.font(.footnote)` | `.foregroundStyle(.secondary)` |

### Standard Formatters (from `Theme.swift`)

- Currency: `decimal.money(currency)` and `decimal.signedMoney(currency)`
- Local `YYYY-MM-DD` strings: `dayString.dayHeading` (`"Wed, Dec 2"`), `dayString.mediumDate` (`"Dec 2, 2026"`)
- `Month`: `month.title` (`"December 2026"`), `month.shortName` (`"December"`)

---

## 4. Radii, Sizing & Spacing

Always use continuous corners: `RoundedRectangle(cornerRadius: R, style: .continuous)` or `Capsule()`.

| Element | Radius / Shape | Size / Padding |
|---|---|---|
| **Small icon container** (`Nudges` KPI, `Profile`/`Investor` answer row, `Expenses` quick link) | `8pt` | `26×26` to `32×32`, icon `14–16pt`, tint `.opacity(0.14)` or `Color(.secondarySystemFill)` |
| **Row / Totals icon** (`CategoryIcon`, `AssetCategoryIcon(.medium)`, `Overview` totals) | `10–11pt` | `36×36` or `40×40`, icon `17pt` `.medium` |
| **Large icon / Avatar** (`AssetCategoryIcon(.large)`, `ProfileView` avatar, `Nudges` idle icon) | `16pt` | `56×56`, icon `24–26pt` |
| **Form fields, Category tiles, Banners, Quick-link rows** | `12pt` | Fields: `minHeight: 46–48`, `.padding(.horizontal, 14)`; Tiles: `minHeight: 60–66` |
| **Primary CTA (`BrandButtonStyle`), Intro header, App logo badge** | `14pt` | CTA: `frame(maxWidth: .infinity, minHeight: 52)` |
| **Feature cards (KPI cards, `valueAndDateCard`, `identityCard`)** | `16pt` | `.padding(14–16)` |
| **Badges, Currency pills, Progress tracks, Toasts** | `Capsule()` | Progress track height: `6–8pt` (`12pt` for `TierMeter`); Badge padding: `8pt × 3pt` |
| **Category selector grid (`LazyVGrid`)** | `12pt` tiles | `spacing: 8`; `4` columns (`ExpenseCategory`, `AssetCategory.ownedCases`) or `3` columns (`AssetCategory.debtCases`) |
| **Scroll / Sheet content padding** | — | `.padding(20)` (`VStack` spacing `20–22`); Auth screen: `.padding(24)`, `.frame(maxWidth: 480)` |

---

## 5. Reusable Components

Prefer reusing existing components over inventing new variants:

- **`BrandButtonStyle`** (`Theme.swift`): Full-width `52pt` `.brandGradient` button with `14pt` radius, `.headline` white label, `0.98` press scale, `0.5` disabled opacity.
- **`ErrorBanner(message:)`** (`Theme.swift`): Red-tinted `12pt` card with `exclamationmark.circle.fill` and `.subheadline` text. Inside a `List`, pair with `.listRowInsets(EdgeInsets())` and `.listRowBackground(Color.clear)` when full-bleed.
- **`CategoryIcon(category:)`** & **`AssetCategoryIcon(category:size:)`** (`Theme.swift`): `40×40` (or `56×56` `.large`) `Color(.secondarySystemFill)` rounded icon tiles using SF Symbols from `ExpenseCategory.symbol` / `AssetCategory.symbol`.
- **`ChangeBadge(current:previous:currency:showAmount:positiveIsGood:)`** (`Theme.swift`): Capsule delta pill with `arrow.up.right` / `arrow.down.right` / `minus`. Set `positiveIsGood: false` for liabilities/debts.
- **`AccountMenu`** (`AccountMenu.swift`): `32×32` circular `.brandGradient` initials button in toolbar `.trailingAction` opening profile, base currency picker, and sign out.
- **`InvestorProfileBanner`** (`InvestorProfileGate.swift`): Placed right under the screen subtitle on top-level financial tabs (`Overview`, `Assets`, `Debts`, `Expenses`, `Shopping`) when profile is missing, expired, or due soon.
- **`ValueLineChart(points:currency:accessibilityTitle:)`** (`ValueLineChart.swift`): `190pt` Swift Charts line + `.brand` gradient area + interactive `RuleMark` scrub callout (`.regularMaterial`, `8pt` radius). Fallback to a `110pt` dashed box when `< 2` points.
- **`DailyChartView(stats:currency:)`** (`DailyChartView.swift`): `170pt` Swift Charts `BarMark` daily spend chart. **Gotcha**: keep automatic bar width (`BarMark(width: .ratio(...))` draws nothing on numeric `Int` axes) and keep `chartXScale(domain:)` as `ClosedRange<Int>`.
- **Sheet Helpers (`AssetEditorSheets.swift`)**: Follow the `SheetField`, `CurrencyMenuPicker`, `SheetBottomActionBar`, and `FieldErrorText` pattern for new modal editors.

---

## 6. Multiplatform & Navigation Rules

Configured in `MainShellView.swift` and `PlatformCompat.swift`:

- **Adaptive shell**:
  - **Compact width (iPhone)**: 5-tab `TabView` (`Overview`, `Assets`, `Debts`, `Expenses`, `Investing`). Secondary tabs (`Shopping`, `Nudges`) are linked from `ExpensesView` via `quickLinkRow`; `Profile` is presented as a sheet from `AccountMenu`.
  - **Regular width (iPad) & macOS**: `NavigationSplitView` sidebar (`min: 190, ideal: 220, max: 260`; detail `min: 680, ideal: 880`) listing all 7 primary sections + `Account` → `Profile`.
- **Always use `PlatformCompat.swift` modifiers** instead of ad-hoc `#if os(iOS)` checks:
  - `.insetGroupedList()` on primary `List` views
  - `.inlineNavigationTitle()` on detail views and modal sheets
  - `.keyboard(.url | .email | .decimal | .number)` on text fields
  - `.noAutocapitalization()` on usernames/URLs
  - `ToolbarItem(placement: .trailingAction)` for trailing toolbar actions
  - `Color.secondarySystemBackground` for form/card surfaces
- **macOS sheet sizing**: Constrain modal sheets on macOS (`#if os(macOS) .frame(minWidth: 460–480, idealWidth: 500–520, minHeight: 460–560, idealHeight: 520–620) #endif`).

---

## 7. Screen & Sheet Blueprints

### Standard List Screen

1. **Subtitle + Gate Banner Section**: `.font(.subheadline).foregroundStyle(.secondary)` one-liner + `InvestorProfileBanner()`, with `.listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))` and `.listRowBackground(Color.clear)`.
2. **State Handling (4 standard states)**:
   - **Loading**: Centered `ProgressView()` with `.listRowBackground(Color.clear)`.
   - **Error (no data)**: `Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)` + `Button("Try again")`.
   - **Empty**: `ContentUnavailableView` with SF Symbol, plain-language description, and `.buttonStyle(.borderedProminent).tint(.brand)` CTA; for full-screen empty states inside a `List`, apply `.containerRelativeFrame(.vertical) { length, _ in max(length - 120, 280) }` and `.listRowBackground(Color.clear)`.
   - **Loaded**: Grouped sections + `.refreshable { ... }`.
3. **Attribution Footnote**: `Label(..., systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)` at the bottom when showing FX-converted totals or guidance.
4. **Floating Bottom CTA (when screen has a primary thumb action like `ExpensesView`)**: `.overlay(alignment: .bottom)` with `BrandButtonStyle()` + `.shadow(color: .brand.opacity(0.35), radius: 14, y: 6)` and a `Color.clear.frame(height: 64)` bottom `Section` so the last row is never obscured.

### Standard Modal Editor Sheet

1. `NavigationStack` → `ScrollView` → `VStack(alignment: .leading, spacing: 20).padding(20)`
2. `.scrollDismissesKeyboard(.interactively)`
3. `.inlineNavigationTitle()` + `.toolbar` with `Cancel` (`.cancellationAction`) and `Add` / `Save` (`.confirmationAction`, swapped for `ProgressView()` while saving)
4. `.safeAreaInset(edge: .bottom)` pinned `BrandButtonStyle()` primary button on `.background(.bar)`
5. Inline field validation (`FieldErrorText`, `.red.opacity(0.65)` stroke on error, cleared `.onChange`) + `ErrorBanner` for server errors
6. `.sensoryFeedback(.success, trigger: saved)` and `.interactiveDismissDisabled(isSaving)`

---

## 8. Accessibility, Code Style & Verification

- **Accessibility**:
  - Combine multi-part rows (`.accessibilityElement(children: .combine)`).
  - Hide decorative icons (`.accessibilityHidden(true)`).
  - Provide `.accessibilityLabel(...)` on all icon-only toolbar buttons and `.accessibilityAddTraits(selected ? .isSelected : [])` on custom grid tiles.
  - **Preserve existing `.accessibilityIdentifier(...)` values** (`login.username`, `login.password`, `login.signIn`, `account.menu`, `expenses.add`, `editor.amount`, `editor.currency`, `editor.description`, `editor.save`, `category.<rawValue>`) — XCUITest relies on them.
- **SwiftUI & Architecture**:
  - 4-space indentation, `@State private var` for local view state, `@Observable` models, `async`/`await` (no Combine), no force unwrapping.
  - Include `#Preview` blocks with `.environment(SessionStore())` where helpful for rapid iteration.
- **Project Workflow**:
  - When adding new Swift files, register them in `personal_financial_ios/project.yml` and regenerate with `(cd personal_financial_ios && xcodegen generate)`.
  - Validate edits using `XcodeRefreshCodeIssuesInFile` and `BuildProject` (or `RenderPreview` when iterating visually).
