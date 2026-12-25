# Shortcut List Order Cycle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a toolbar button beside search that cycles the displayed shortcut order through current, A–Z, Z–A, action type, then current.

**Architecture:** Keep ordering as a pure display transformation in `ShortcutOrdering.swift`; the app model owns the current cycle state. Filter the stored shortcuts by the existing search term, then order that result without mutating saved data.

**Tech Stack:** Swift 6, SwiftUI, ShortcutCore.

**Spec:** `docs/superpowers/specs/2026-12-21-shortcut-order-cycle-design.md`

## Global Constraints

- Preserve the macOS 14+ target and current SwiftUI toolbar/search behavior.
- Keep “ordine attuale” equal to the existing saved array order.
- Sorting must not mutate or rewrite shortcut data; no new dependencies or settings.

## Review Focus

- Equal names can jump unpredictably — tests assert ties preserve the current order in both name directions.
- Action groups can reverse or scramble stored order — tests assert App → Sito → File/Cartella and stable order within each group.
- Cycling can skip or fail to wrap — tests assert the full four-mode cycle including return to current order.
- Empty results or search can break ordering — tests assert empty input stays empty and searching still uses the existing filter.

---

### Task 1: Pure ordering and cycle

**Files:**
- Create: `Sources/ShortcutApp/ShortcutOrdering.swift`
- Create: `Tests/ShortcutOrderingChecks/main.swift`

**Interfaces:**
- `ShortcutListOrder`: `.current`, `.nameAscending`, `.nameDescending`, `.actionType`.
- `ShortcutListOrder.next` returns the next mode in the approved cycle.
- `ShortcutListOrder.title` returns `Ordine attuale`, `A–Z`, `Z–A`, or `Tipo di azione`.
- `ShortcutListOrder.applying(to:)` returns an ordered copy of `[ShortcutDefinition]`.
- `ShortcutListOrder.applying(to:matching:)` filters using the existing `matches(searchTerm:)` behavior, then applies the selected order.

- [x] **Step 1: Write standalone checks first.** Cover exact cycle/wrap, current order, A–Z and Z–A with stable ties, App → Sito → File/Cartella with stable group order, empty input, and search filtering combined with ordering.
- [x] **Step 2: Run the checks and confirm they fail** because `ShortcutListOrder` is missing.
- [x] **Step 3: Implement the enum and both `applying` methods** in `ShortcutOrdering.swift`; use localized case-insensitive name comparison, preserve original order for ties, and preserve original order within action groups.
- [x] **Step 4: Run the standalone checks.** Expected: all ordering and cycle assertions pass.

### Task 2: Search-adjacent toolbar control

**Files:**
- Modify: `Sources/ShortcutApp/ShortcutApp.swift`
- Modify: `Sources/ShortcutApp/ShortcutHomeView.swift`

**Interfaces:**
- `ShortcutAppModel.shortcutListOrder` starts at `.current`.
- `ShortcutAppModel.cycleShortcutListOrder()` advances to `.next`.
- `filteredShortcuts` delegates filtering and ordering to `shortcutListOrder.applying(to:matching:)`.

- [x] **Step 1: Add the model’s current order and cycle method** in `ShortcutAppModel`; confirm “ordine attuale” is the initial state.
- [x] **Step 2: Make `filteredShortcuts` return `shortcutListOrder.applying(to:matching: searchText)`.**
- [x] **Step 3: Add an icon-only sort button beside the search field** in the window toolbar. Each click calls `cycleShortcutListOrder()`; its help and accessibility label announce the active order.
- [x] **Step 4: Run the standalone ordering checks, existing Settings and editor checks, `swift run ShortcutCoreChecks`, and `swift build`.** Expected: all checks pass and the app compiles.
- [x] **Step 5: Build and open the app; verify the button is beside search, cycles through all four states, and search continues to filter the displayed order.** Button placement was visually verified; cycle/filter behavior is covered by the standalone checks because UI automation was denied.
