# Appearance customization

## Intent

Make Shortcut Launcher feel more personal while keeping the simple, native macOS utility character. The chosen direction is per-area Liquid Glass.

## Goals

- Add a global **Sistema / Chiaro / Scuro** appearance choice.
- Let the user customize the main shortcut cards, editor, and settings surfaces independently.
- Keep translucent cards and glass styling readable, including over light and dark themes.
- Preserve macOS 14+ support. Use native Liquid Glass when the OS provides it and a native material fallback on older macOS.

## Non-goals

- Do not redesign the app’s workflows or replace native typography and controls.
- Do not add a separate setting for every button or text field.
- Do not require macOS 26+ or add dependencies.

## Approaches

- **Global glass controls:** one shared appearance profile across the app. Simpler, but does not meet the user’s request for per-area customization.
- **Per-area appearance (chosen):** one global theme plus separate glass, tint, and density settings for the main cards, editor, and settings. This gives meaningful control without a sprawling control-by-control editor.
- **macOS 26+ only:** use Liquid Glass everywhere with no older-system fallback. Rejected because it would drop the app’s existing macOS 14+ support.

## Design

Theme is global and defaults to **Sistema**. Each of the three named areas gets a **Vetro** level, a curated tint choice, and a **Compatta / Confortevole** density choice. Defaults use balanced translucency and comfortable spacing. Glass applies to surface backgrounds and cards, not text itself; contrast and readable controls take priority over transparency.

On systems with Liquid Glass, use the native effect for app surfaces. On earlier supported systems, use SwiftUI materials with matching tint and opacity choices.

## Approval boundary

This design covers the appearance controls and their visual application only. Existing shortcut data, actions, launch-at-login, Dock behavior, and window flows remain unchanged.
