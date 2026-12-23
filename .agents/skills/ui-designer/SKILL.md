---
name: ui-designer
description: Cross-platform design system, visual tokens, unified modal/sheet blueprints, component patterns, layout rules, charts, loading feedback, and UX conventions for Wanaka Personal Financial across Web (Phoenix LiveView + Tailwind v4 in personal_financial_phoenix/), Apple (SwiftUI iOS 17+/iPadOS/macOS 14+ in personal_financial_ios/), and Android (Jetpack Compose Material 3 in personal_financial_android/). Use whenever designing, building, or updating any screen, modal, sheet, card, badge, chart, or UI component on any platform in this monorepo.
---

# Personal Financial — Cross-Platform UI Designer Skill

Use this skill whenever creating or modifying UI views, modals, or sheets across **Wanaka Personal Financial**:
- **Web (Phoenix LiveView + Tailwind CSS v4)**: `personal_financial_phoenix/lib/personal_financial_web/` & `assets/`
- **Apple (SwiftUI — iOS 17+, iPadOS, macOS 14+)**: `personal_financial_ios/PersonalFinancial/`
- **Android (Jetpack Compose — Material 3)**: `personal_financial_android/app/src/main/kotlin/com/mtirao/personalfinancial/ui/`

It captures the shared visual language, color tokens, typography, spacing, **unified modal/sheet chrome across all three platforms**, reusable components, charts, loading feedback, and accessibility conventions so every new or updated surface feels cohesive immediately.

---

## 1. Design Philosophy

- **One recognizable fintech identity, native to each platform**:
  - **Web**: Crisp Tailwind v4 cards (`rounded-2xl`, subtle slate borders, dark-mode parity), `<.modal_sheet>` dialogs with pinned headers/footers, and LiveView PubSub real-time updates.
  - **Apple**: Native SwiftUI `List` (`.insetGroupedList()`), `NavigationStack`, `NavigationSplitView`, `ContentUnavailableView`, and system materials (`.bar`, `.thinMaterial`, `.regularMaterial`).
  - **Android**: Material 3 `Scaffold`, `TopAppBar`, `ModalBottomSheet(skipPartiallyExpanded = true)`, adaptive Phone/Tablet navigation, and `Surface` cards.
- **Calm hierarchy with brand energy**: Neutral system/slate surfaces let emerald (`#059669` / `#10B981`) and sky (`#0EA5E9`) accents draw attention to primary CTAs, charts, progress bars, selected tiles, and positive outcomes.
- **Scannable numbers everywhere**: Every currency amount, percentage, count, quantity, and score uses tabular numerals (`tabular-nums` on Web, `.monospacedDigit()` on Apple, `.tabular()` on Android); hero totals use rounded bold display typography.
- **Thumb-first quick entry on mobile**: Primary actions sit within thumb reach (pinned `.safeAreaInset(edge: .bottom)` bars on SwiftUI sheets, pinned `<:footer>` bars on Web modals, full-width `BrandButton` on Android sheets).
- **Clear feedback for every action**: Always show visual progress during server/network calls (top shimmer bar + `.phx-click-loading` / `.phx-submit-loading` + explicit `role="status"` spinners on Web; `ProgressView` inside buttons/toolbars on Apple & Android).
- **Respect guest/shared boundaries**: Public shared surfaces (e.g., `/shared/shopping/:token` and native `SharedShoppingListSheet` / `SharedShoppingListScreen`) must work without authentication and expose **only** the actions recipients are allowed to perform.

---

## 2. Color Tokens & Semantic Usage

### Brand & Accent

| Concept | Hex / Value | Web (Tailwind v4) | Apple (`Theme.swift`) | Android (`Theme.kt`) |
|---|---|---|---|---|
| **Primary Brand (Emerald)** | `#059669` (light) / `#10B981` (500) | `brand-600`, `brand-500`, `brand-50`, `brand-400` | `Color.brand` (`AccentColor`) | `BrandEmerald` |
| **Secondary Brand (Sky)** | `#0EA5E9` | `sky-500`, `sky-50`, `sky-700` | `Color.brandSky` | `BrandSky` |
| **Brand Gradient** | `#10B981` → `#0EA5E9` | `bg-gradient-to-br from-brand-500 to-sky-500` | `.brandGradient` | `BrandGradient` |

### Surfaces & Borders

| Role | Web | Apple | Android |
|---|---|---|---|
| **Page canvas** | `bg-slate-50 dark:bg-slate-950` | Grouped `List` / system background | `MaterialTheme.colorScheme.background` |
| **Primary card / modal** | `bg-white dark:bg-slate-900` + `border-slate-200 dark:border-slate-800` | `Color(.secondarySystemGroupedBackground)` (iOS) / `.controlBackgroundColor` (macOS) | `SectionCard` (`surface`) |
| **Inset section / field / tile surface** | `bg-slate-50/60 dark:bg-slate-950/40` + `border-slate-200/80 dark:border-slate-800` | `Color.secondarySystemBackground` + `1pt` `Color.primary.opacity(0.05–0.06)` border | `surfaceVariant.copy(alpha = 0.42f–0.65f)` + `outlineVariant.copy(alpha = 0.45f)` |
| **Secondary fill / pills / tracks** | `bg-slate-100 dark:bg-slate-800` | `Color(.secondarySystemFill)` | `MaterialTheme.colorScheme.surfaceVariant` |
| **Dashed empty placeholder** | `border-dashed border-slate-200 dark:border-slate-800` | `.strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))` | Dashed outline / subtle placeholder card |

### Semantic Status Colors

| State | Web | Apple | Android | Example |
|---|---|---|---|---|
| **Positive / Good** | `emerald-600/700`, `bg-emerald-50 dark:bg-emerald-950/40` | `Color.brand` (or `.green`), `.opacity(0.12–0.15)` | `BrandEmerald` (`0.13f` bg) | Gains, rescued cash, `"Completed"`, `"Current"`, `"Cheapest"` |
| **Error / Destructive** | `rose-600/700/800`, `bg-rose-50 dark:bg-rose-950/40` | `Color.red`, `.red.opacity(0.10–0.12)`, `.red.opacity(0.65)` border | `StatusRed` / `colorScheme.error` | Validation & server alerts, delete/revoke actions |
| **Warning / Open / Pending** | `amber-600/700/900`, `bg-amber-50 dark:bg-amber-950/40` | `Color.orange`, `.orange.opacity(0.12–0.15)` | `StatusOrange` (`0.13f` bg) | Open shopping list, offline banner, expired investor review, Yahoo quote fallback |
| **Info / Shared** | `sky-600/700`, `bg-sky-50 dark:bg-sky-950/40` | `Color.brandSky` (`0.14` bg) | `BrandSky` (`0.13f` bg) | Shared shopping list badge & share modal icon |

---

## 3. Typography, Radii & Spacing

### Type Scale (Apple Reference + Cross-Platform Parity)

| Role | Apple (SwiftUI) | Web (Tailwind v4) | Android (Material 3) |
|---|---|---|---|
| **Hero KPI** | `.font(.system(.largeTitle, design: .rounded, weight: .bold))` + `.monospacedDigit()` + `.contentTransition(.numericText())` | `text-3xl font-bold tracking-tight tabular-nums` | `headlineLarge` / `displaySmall` + `.tabular()` |
| **Month / Sheet Primary Amount** | `.font(.system(size: 34...44, weight: .semibold, design: .rounded))` + `.monospacedDigit()` | `text-lg` / `text-base font-semibold tabular-nums` | `headlineMedium.tabular()` |
| **Modal / Sheet Title** | `.inlineNavigationTitle()` (`navigationTitle`) | `text-base font-semibold tracking-tight` | `titleLarge`, `FontWeight.SemiBold` |
| **Sheet Intro / Subtitle** | `.font(.subheadline).foregroundStyle(.secondary)` | `text-xs leading-relaxed text-slate-500 dark:text-slate-400` | `bodySmall`, `onSurfaceVariant` |
| **Field Section Label** | `.font(.subheadline.weight(.medium)).foregroundStyle(.secondary)` | `text-xs font-semibold uppercase tracking-wide text-slate-500 dark:text-slate-400` | `labelLarge`, `onSurfaceVariant` |
| **List Row Title / Value** | `.body.weight(.medium)` / `.body.weight(.semibold)` + `.monospacedDigit()` | `text-sm font-medium` / `text-sm font-semibold tabular-nums` | `bodyLarge` / `bodyMedium.tabular()` |
| **Pills / Tile Labels** | `.caption.weight(.semibold)` / `.caption2.weight(.medium)` | `text-xs font-medium` / `text-[11px] font-semibold` | `labelSmall` / `labelMedium` |

### Radii & Control Sizing

Always use continuous corners on Apple (`RoundedRectangle(cornerRadius: R, style: .continuous)`), `RoundedCornerShape(R.dp)` on Android, and `rounded-xl` / `rounded-2xl` on Web:

| Element | Web | Apple | Android |
|---|---|---|---|
| **Modal / Feature card** | `rounded-2xl` (`16px`) | `16pt` (`14pt` intro header) | `16.dp` (`14.dp` switch card) |
| **Form inputs, Pickers, Tiles, Banners** | `rounded-xl` (`12px`), **exact `h-11` (44px)** for all single-line controls | `12pt`, `minHeight: 46` | `12.dp` (`OutlinedTextField`, tile cards `64.dp` height) |
| **Header Icon Badge** | `size-10` (`40px`), `rounded-xl`, `ring-1 ring-inset` | `42×42` `12pt` (`SheetIntroHeader`) / `52×52` `14pt` (`SheetIdentityCard`) | `44.dp`, `12.dp` radius (`SheetHeader`) |
| **Primary CTA Button** | `rounded-xl px-4 py-2 text-sm font-semibold` | `14pt`, `minHeight: 52` (`BrandButtonStyle`) | `14.dp`, `minHeight: 52.dp` (`BrandButton`) |
| **Badges / Currency Pills / Progress** | `rounded-full` | `Capsule()` | `CircleShape` |
| **Category / Unit Tile Grids** | 4 cols categories (`grid-cols-3 sm:grid-cols-4`), 3 cols pricing units (`grid-cols-3`) | 4 cols (`ExpenseCategory`, owned assets), 3 cols (debts, `PricingUnit`) | 4 cols (`ExpenseCategoryGrid`), 3 cols (`PricingUnitGrid`) |

---

## 4. Unified Modal & Sheet System (All 3 Platforms)

Every editor and detail modal/sheet across the entire app MUST follow this shared anatomy:
1. **Header with Tinted Icon Badge + Title + Subtitle + Close/Cancel Action**
2. **Inline Error / Status Banner** (above fields when present)
3. **Grouped Tinted Section Cards** for coupled inputs (e.g. Amount + Currency, Date + Currency, Unit + Total Price, Target + Saved)
4. **Visual Tappable Tile Grids** for Categories (4-col) and Pricing Units (3-col) instead of raw dropdowns
5. **Styled Toggle Cards** (title + helper subtitle + switch/checkbox) for boolean options (e.g. *Mark as purchased*, *Arm weekly preventive alerts*, *Prefer ESG*)
6. **Pinned Footer / Bottom Action Bar** (stays visible while body scrolls)

### 4.1 Web (Phoenix LiveView) — `ModalComponents`

Defined in `personal_financial_phoenix/lib/personal_financial_web/components/modal_components.ex` (auto-imported into every LiveView via `PersonalFinancialWeb.html_helpers/0`) and styled in `assets/css/app.css`.

- **Shell**: Always wrap dialogs in `<.modal_sheet id="..." title="..." subtitle="..." icon={:cart | :store | :tag | :scale | :wallet | :chart | :receipt | :target | :shield | :pencil | :share | :sparkles} tone={:brand | :emerald | :amber | :rose | :sky} size={:sm | :md | :lg | :xl} on_close="..." form_submit="...">` with `<:footer>` slot.
  - Built-in features: `bg-slate-950/60 backdrop-blur-sm`, `role="dialog" aria-modal="true"`, `phx-window-keydown={@on_close} phx-key="escape"`, pinned tinted header with crisp SVG close button (never raw `✕` text), scrollable body, and pinned footer.
  - When `form_submit` is set, `<.modal_sheet>` wraps both the scrollable body and `<:footer>` in a single `<form>` so Enter-to-submit and `Phoenix.LiveViewTest.form/3` work cleanly.
- **Alerts & Buttons**: Use `<.modal_alert tone={:error | :warning | :success | :info} message={...} />`, `modal_cancel_button_class()`, and `modal_primary_button_class()`.
- **CRITICAL — Uniform Input & Picker Heights (`h-11` / 44px)**:
  - Single-line `<input>` (`text`, `number`, `date`, `time`): always use `modal_input_class()` (fixed `h-11`).
  - `<select>` pickers: **always use `modal_select_class()`** (applies `.wanaka-select` from `app.css` with `appearance: none; -webkit-appearance: none;` + inline SVG chevron + `h-11`). Without `appearance: none`, macOS Safari ignores height/padding and renders `<select>` shorter than adjacent text inputs.
  - Multi-line `<textarea>`: always use `modal_textarea_class()` (uses `py-2.5` without fixed `h-11`).
  - Side-by-side grid columns: give **every** column's label wrapper the same explicit row height (`<div class="flex h-5 items-center justify-between">`, or `h-6` when a column has an inline action button like `Fetch Yahoo price`) so top and bottom edges of pickers and inputs align pixel-for-pixel.
  - Native `input[type="date"]` and `input[type="time"]` vertical centering is enforced globally in `app.css` via `display: inline-flex; align-items: center;` + `::-webkit-datetime-edit`, `::-webkit-date-and-time-value`, and `::-webkit-calendar-picker-indicator`.
- **Visual Radio Tile Grids**: For category and pricing-unit selectors inside `<form phx-submit>`, use `<label><input type="radio" name="..." value={...} class="peer sr-only" /><div class="... peer-checked:border-brand-500 peer-checked:bg-brand-50 peer-checked:text-brand-700 ...">...</div></label>` — gives tappable cards while keeping native HTML form submission and test compatibility.
- **Copy-to-Clipboard**: Use `phx-hook="CopyButton" data-copy-text={url} data-copy-target="input_id"` (`assets/js/app.js`) with a `<span data-copy-label>Copy link</span>` child.

### 4.2 Apple (SwiftUI) — `Support/SheetChrome.swift`

Shared components live in `personal_financial_ios/PersonalFinancial/Support/SheetChrome.swift` (do **not** duplicate private `SheetField` / `SheetBottomActionBar` structs in feature folders):

- `SheetIntroHeader(symbol:tint:description:)` — `42×42` rounded-12 icon badge + subheadline inside rounded-14 `secondarySystemBackground` card with `1pt` subtle border.
- `SheetIdentityCard(symbol:tint:title:subtitle:trailing:)` — `52×52` rounded-14 icon badge + headline/subtitle + optional trailing capsule badge (used when editing an existing record).
- `SheetField(label:trailing:error:content:)` — label + optional `"Optional"` trailing hint + rounded-12 `minHeight: 46` surface + `SheetFieldErrorText`.
- `SheetCurrencyPicker(currency:accessibilityId:)` — capsule `Menu` currency picker.
- `SheetBottomActionBar(title:savingTitle:isSaving:isDisabled:accessibilityId:action:)` — pinned `.safeAreaInset(edge: .bottom)` bar with top `Divider()`, `.bar` background, and full-width `BrandButtonStyle()` button.
- `SheetFieldErrorText` — red `exclamationmark.circle.fill` caption.

**Mandatory SwiftUI Sheet Rules**:
1. Structure: `NavigationStack` → `ScrollView` → `VStack(alignment: .leading, spacing: 20).padding(20)` (never bare SwiftUI `Form` for editor sheets).
2. **NEVER place `Button("Cancel")` inline inside the `ScrollView` beside `headerCard`!** Always place `Cancel` in `.toolbar`:
   ```swift
   .toolbar {
       ToolbarItem(placement: .cancellationAction) {
           Button("Cancel") { dismiss() }
               .disabled(isSaving)
       }
       ToolbarItem(placement: .confirmationAction) {
           if isSaving {
               ProgressView()
           } else {
               Button(editing == nil ? "Add" : "Save") { save() }
                   .fontWeight(.semibold)
           }
       }
   }
   ```
3. Always include `.scrollDismissesKeyboard(.interactively)`, `.inlineNavigationTitle()`, `.safeAreaInset(edge: .bottom)` with `SheetBottomActionBar`, `.interactiveDismissDisabled(isSaving)`, `.sensoryFeedback(.success, trigger: saved)`, and `#if os(macOS) .frame(minWidth: 460, idealWidth: 500, minHeight: 500, idealHeight: 620) #endif`.
4. Always use `PlatformCompat.swift` modifiers (`.insetGroupedList()`, `.inlineNavigationTitle()`, `.keyboard(...)`, `.noAutocapitalization()`, `ToolbarItem(placement: .trailingAction)`, `Color.secondarySystemBackground`).

### 4.3 Android (Jetpack Compose Material 3) — `ui/components/SheetChrome.kt`

Shared components live in `personal_financial_android/app/src/main/kotlin/com/mtirao/personalfinancial/ui/components/SheetChrome.kt` alongside `CommonComponents.kt`:

- `SheetHeader(icon, title, subtitle, onDismiss, dismissEnabled, accentColor, trailingAction)` — `44.dp` rounded-12 tinted icon badge + `titleLarge` SemiBold title + `bodySmall` subtitle + circular `Icons.Rounded.Close` dismiss button + `HorizontalDivider`.
- `SheetSectionCard(modifier, content)` — rounded-16 `surfaceVariant.copy(alpha = 0.42f)` card with hairline border for grouped fields.
- `SheetSwitchCard(title, subtitle, checked, onCheckedChange)` — tappable rounded-14 card with `Switch`.
- `ExpenseCategoryGrid(selected, onSelect, label)` — 4-column visual icon tile grid (used in both `ShoppingListEditorSheet` and `ExpenseEditorSheet`).
- `PricingUnitGrid(selected, onSelect, label)` — 3-column visual unit tile grid (used in `ProductEditorSheet` and `ShoppingItemEditorSheet`).

**Mandatory Android Sheet Rules**:
1. Always pass `sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)` and `onDismissRequest = { if (!isSaving) onDismiss() }`.
2. Start every `ModalBottomSheet` content `Column` with `SheetHeader(...)` followed by `serverError?.let { ErrorBanner(message = it) }`.
3. Use `BrandButton(text = ..., isLoading = isSaving, onClick = ...)` as the primary CTA; use `OutlinedTextField(..., shape = RoundedCornerShape(12.dp))` with `FieldErrorText(...)` for inputs.

---

## 5. Key Reusable Components & Screen Patterns

### Shared Pattern: Investor Profile Screen
Unified across Web (`investor_profile_live.ex`), Apple (`InvestorProfileView.swift`), and Android (`InvestorProfileScreen.kt`):
- Annual review status bar (`Current` / `Review due soon` / `Expired`)
- Risk tier hero card with 5-band color-coded `TierMeter`
- Side-by-side / stacked **Financial capacity** vs **Risk tolerance** score breakdown
- Ranked **Target allocation** bars (sorted descending)
- 8-item **Your answers** grid with icon badges
- Discovery empty state when not yet assessed + 2-step **Investor Risk Assessment** modal with tappable radio choice cards

### Shared Pattern: Guest-Accessible Shared Shopping List
- **Owner Share Modal**: Displays read-only shareable URL (`https://finance.wanaka.com.ar/shared/shopping/<token>`), Copy button, native OS share button (`ShareLink` on Apple, `Intent.ACTION_SEND` on Android), clear 4-bullet permissions summary, and destructive **Stop sharing** revoke confirmation.
- **Recipient Viewer**:
  - Web (`/shared/shopping/:token`, `SharedShoppingLive`): standalone public layout without private nav sidebar, live PubSub sync, progress bar, running total, tap checkbox to mark bought, **Price** button opening restricted `Update price` modal, and **Open in app** (`wanaka://shared/shopping/:token`) pill.
  - Apple (`SharedShoppingListSheet` presented from `RootView.onOpenURL`) & Android (`SharedShoppingListScreen` presented from `MainActivity` `RootApp`): work **whether signed in or signed out**, with identical restricted permissions (purchased toggle + price sheet only).

### Charts & Loading States
- **Apple Charts**:
  - `ValueLineChart(points:currency:accessibilityTitle:)` (`ValueLineChart.swift`): `190pt` line + `.brand` gradient area + interactive `RuleMark` scrub callout (`.regularMaterial`, `8pt` radius); `110pt` dashed fallback when `< 2` points.
  - `DailyChartView(stats:currency:)` (`DailyChartView.swift`): `170pt` `BarMark` chart. **Gotcha**: keep automatic bar width (`BarMark(width: .ratio(...))` draws nothing on numeric `Int` axes) and keep `chartXScale(domain:)` as `ClosedRange<Int>`.
- **Web Loading Feedback**:
  - Global `#wanaka-progress-bar` shimmer (`app.js` + `app.css`) on LiveView navigation/loading (>120ms debounce).
  - Automatic inline spinners on `.phx-click-loading` and `.phx-submit-loading button[type="submit"]`.
  - Explicit `role="status" aria-live="polite"` centered spinners for slow async tasks (Equity Insights AI narrative, Yahoo quote lookup).

### Standard Apple List Screen Blueprint
1. Subtitle + `InvestorProfileBanner()` section (clear row background, compact insets).
2. 4 standard states: Loading (`ProgressView`), Error (`exclamationmark.triangle` + `Try again`), Empty (`ContentUnavailableView` with `.borderedProminent` `.brand` CTA), Loaded (`.insetGroupedList()` + `.refreshable`).
3. Attribution `Label(..., systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)` when showing FX-converted totals or guidance.
4. Floating bottom CTA (e.g. `ExpensesView`): `.overlay(alignment: .bottom)` with `BrandButtonStyle()` + emerald shadow and a `64pt` clear spacer section at the bottom of the list.

### Apple Navigation Shell
- **Compact width (iPhone)**: 5-tab `TabView` (`Overview`, `Assets`, `Debts`, `Expenses`, `Investing`); `Shopping` and `Nudges` linked from `ExpensesView` via `quickLinkRow`; `Profile` presented as a sheet from `AccountMenu`.
- **Regular width (iPad) & macOS**: `NavigationSplitView` sidebar (`min: 190, ideal: 220, max: 260`; detail `min: 680, ideal: 880`) listing all 7 sections + `Account` → `Profile`.

---

## 6. Accessibility, Testing & Verification

- **Apple Accessibility Identifiers (MUST preserve for XCUITest)**:
  - `login.username`, `login.password`, `login.signIn`, `account.menu`, `expenses.add`, `editor.amount`, `editor.currency`, `editor.description`, `editor.save`, `category.<rawValue>`.
  - Combine multi-part rows (`.accessibilityElement(children: .combine)`), hide decorative icons (`.accessibilityHidden(true)`), and add `.accessibilityAddTraits(selected ? .isSelected : [])` on custom grid tiles.
- **Web Accessibility & LiveView Test Compatibility**:
  - Preserve `role="dialog"`, `aria-modal="true"`, `aria-labelledby`, and `phx-key="escape"` on modals via `<.modal_sheet>`.
  - Keep form `phx-submit` names and input `name="..."` attributes stable so `core_live_test.exs`, `phase5_live_test.exs`, and `equity_valuation_live_test.exs` pass.
- **Project Workflow & Verification**:
  - **Web (Phoenix)**:
    ```bash
    (cd personal_financial_phoenix && mix assets.build && mix compile --warnings-as-errors && MIX_ENV=prod mix compile --warnings-as-errors && mix test --warnings-as-errors)
    ```
  - **Apple (SwiftUI)**: After adding/removing Swift files or changing `project.yml`, run `(cd personal_financial_ios && xcodegen generate)`. Verify with:
    ```bash
    (cd personal_financial_ios/Packages/PersonalFinancialKit && swift test)
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project personal_financial_ios/PersonalFinancial.xcodeproj -scheme PersonalFinancial -destination 'generic/platform=iOS Simulator' -derivedDataPath personal_financial_ios/build/DerivedData CODE_SIGNING_ALLOWED=NO build
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project personal_financial_ios/PersonalFinancial.xcodeproj -scheme PersonalFinancial -destination 'platform=macOS' -derivedDataPath personal_financial_ios/build/DerivedData CODE_SIGNING_ALLOWED=NO build
    ```
  - **Android (Jetpack Compose)**:
    ```bash
    (cd personal_financial_android && ./gradlew :core:test :app:testDebugUnitTest :app:lintDebug :app:assembleDebug)
    ```
