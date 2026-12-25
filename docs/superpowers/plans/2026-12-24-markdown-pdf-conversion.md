# Markdown to PDF Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Add native `.md`/`.markdown` → PDF conversion to the existing file-conversion menu.

**Architecture:** A new `MarkdownPDFConversionProvider` in `ShortcutConversion` parses Markdown with Foundation and renders paginated A4 output with Core Text/Core Graphics. `NativeConversionProvider` registers it; the existing service and UI need no changes.

**Tech Stack:** Swift 6, Foundation `AttributedString(markdown:)`, Core Text, Core Graphics, PDFKit for checks.

**Spec:** `docs/superpowers/specs/2026-12-24-markdown-pdf-conversion-design.md`

## Global Constraints

- macOS 14+, native Apple APIs only; no new dependencies, WebKit, or external converters.
- Output is `<name>-converted.pdf` beside the source; preserve the source and existing files.
- Conversion runs off the main actor, reports progress, and respects cancellation.
- This workspace has no Git metadata: do not run `git commit`; verify with checks and a release build.

## Review Focus

- Empty or whitespace-only `.md` must still produce a valid one-page PDF.
- Malformed Markdown syntax must not fail the conversion; fall back to plain text.
- Long documents and long code lines must paginate without hanging or clipping.
- `.md`/`.markdown` case-insensitively advertise only PDF; unsupported targets still fail.
- Output must extract readable text with PDFKit and preserve the original file.

---

### Task 1: Native Markdown → PDF provider and checks

**Files:**
- Modify: `Sources/ShortcutConversion/NativeConversionProvider.swift` (register provider)
- Create: `Sources/ShortcutConversion/MarkdownPDFConversionProvider.swift`
- Test: `Sources/ShortcutConversionChecks/main.swift`

**Interfaces:**
- Consumes: `ConversionProvider`, `ConversionTarget`, `FileConversionError`, `ConversionProgress`, `FileConversionService.convert(_:to:progress:)`.
- Produces: `MarkdownPDFConversionProvider: ConversionProvider` implementing `destinations(for:)` and `convert(_:to:outputURL:progress:)`.

- [x] **Step 1: Add failing native checks** after the PDF text-extraction checks in `ShortcutConversionChecks/main.swift`:
  - `Appunti.md` with heading, bold/italic, list, link and code block advertises `[ConversionTarget(fileExtension: "pdf")]`; conversion yields `Appunti-converted.pdf`, one page, PDFKit text contains heading items/link text, source bytes unchanged, final progress `.fraction(1)`.
  - `Lungo.markdown` with 140 paragraphs yields more than one page and extracts the last paragraph.
  - Empty `Vuoto.md` yields a valid one-page PDF.
  - Malformed `Rotto.md` (unclosed fence/link syntax plus plain words) converts and extract contains the plain words.
- [x] **Step 2: Run `swift run ShortcutConversionChecks`** and confirm the new assertions fail because `.md` currently advertises no destinations.
- [x] **Step 3: Implement `MarkdownPDFConversionProvider` and register it in `NativeConversionProvider.providers`.**
- [x] **Step 4: Run `swift run ShortcutConversionChecks`**, confirm existing 29 assertions plus new checks pass.
- [x] **Step 5: Update README/spec notes** to mention Markdown → PDF.

### Task 2: App integration and release verification

**Files:**
- Modify: `README.md`
- Verify: `dist/ShortcutApp.app`

- [x] **Step 1: Document Markdown → PDF** in the conversion section (`.md`/`.markdown`, native rendering, text formatting, tables as pipe-separated rows).
- [x] **Step 2: Run final checks**: `swift run ShortcutCoreChecks`, `swift run ShortcutConversionChecks`, standalone editor/menu + ordering checks, `./scripts/build-app.sh`, `sh Tests/AppBundleIconChecks/main.sh dist/ShortcutApp.app`.
- [x] **Step 3: Smoke-test a real Markdown fixture** in a temporary directory through the built conversion service (not in the user's Desktop or app store) if a headless renderer check is needed; confirm PDFKit text.
