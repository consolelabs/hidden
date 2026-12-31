# Design guideline

Visual and interaction standards for Hidden Bar on macOS (DSN-02). Hidden Bar is a native AppKit utility that should feel indistinguishable from first-party macOS System Settings and menu bar controls.

## Color

- Use semantic AppKit system colors only (`NSColor.labelColor`, `secondaryLabelColor`, `controlBackgroundColor`, `separatorColor`, `controlAccentColor`). Never hardcode light-mode or dark-mode RGB values.
- Menu bar icons (arrow, chevron, dot, line, separator, presentation capsule) must use template `NSImage` assets (`isTemplate = true`) so macOS automatically adapts them to light/dark menu bars, tinted wallpapers, and reduced-transparency accessibility settings.
- Optional faded arrow state when collapsed reduces alpha without introducing custom hues.

## Type

- Use native San Francisco system fonts via `NSFont.systemFont(ofSize:weight:)` and standard AppKit text styles (`.headline`, `.body`, `.subheadline`, `.callout`, `.caption1`).
- Keep labels concise so every string fits cleanly across all 13+ supported locales (including verbose locales such as German, French, and Vietnamese) without truncation or clipping.
- Every user-facing string must live in all `.lproj/Localizable.strings` files in the same commit (`LocaleCoverageTests` enforces coverage).

## Spacing and layout

- Settings window uses standard macOS spacing: 20pt outer window margins, 12-16pt section gaps, 8pt vertical control spacing, and right-aligned labels or grouped card sections matching macOS 13+ System Settings.
- All views are built in code with Auto Layout (`translatesAutoresizingMaskIntoConstraints = false`); avoid hardcoded frame widths that break on localization or Dynamic Type / accessibility text sizes.
- Menu bar status items keep minimal horizontal padding so they do not waste scarce space on notched MacBooks.

## Components

- **Settings window (`PreferencesWindowController`):** single window with centered tab switcher (General, Appearance, Advanced, About) and a top status card summarizing active engine state and actionable fixes. The user can drag its height, never its width: a row holds its label left and its control right, and more width only pulls them apart.
- **Shortcut recorder (`ShortcutRecorderRow`):** single reusable control for all global shortcuts; rejects bare letters, refuses duplicate Hidden Bar shortcuts by name, and preserves the prior shortcut on cancel.
- **Context menu:** anchored to the Hidden Bar arrow status item; offers quick toggles (Preferences, Show Everything when needed, Quit) without deeply nested submenus.
- **Transient panels (Direct build):** Palette and Arrivals popovers are non-activating (`NSWindow.StyleMask.nonactivatingPanel`) so they do not steal focus or disrupt the active app unnecessarily.

## States (empty, loading, error)

- **Healthy / working:** status card confirms Hidden Bar is active for the current macOS version and build type (Direct vs App Store).
- **Degraded / blocked (e.g., App Store on macOS 27, missing Accessibility permission, or menu bar overflow behind the notch):** surface a plain-language one-time notice or status card banner explaining why hiding is limited and giving one concrete next action (open System Settings, switch to Direct build, or move icons to always-hidden).
- **Empty / unconfigured:** shortcut rows display a clear placeholder ("Record shortcut"); opt-in features (hover, scroll, shake, palette, presentation) default to off with concise helper text explaining what turning them on does.
- **UI proof requirement:** any PR changing visible UI must verify both light and dark appearance (and one non-English locale when text changes) and attach screenshots or recordings in the PR description or under `docs/verification/`.
