# System design

How Hidden Bar is built (DSN-01). Keep this document current in any PR that changes architecture, state storage, or engine boundaries. Full technical deep-dive lives in `docs/ARCHITECTURE.md`.

## Context

Hidden Bar is a single-process AppKit macOS menu bar utility (~1.5k+ lines of Swift, minimum macOS 13 Ventura) shipped in two build targets from one Xcode project (`Hidden Bar.xcodeproj`):

- **Hidden Bar (Direct):** unsandboxed build distributed via GitHub Releases and Homebrew Cask (`hiddenbar`). Links Sparkle 2 for EdDSA-signed HTTPS self-updates and enables `HIDDENBAR_NATIVE_VISIBILITY` for macOS 27 native hiding, item catalog, palette, arrivals, and presentation mode.
- **Hidden Bar App Store:** sandboxed (`com.apple.security.app-sandbox`) build with hardened runtime, no network entitlement, no Sparkle, and `LegacyLengthEngine` only.

```
+-------------------------------------------------------------------+
| macOS Menu Bar (right to left)                                    |
|   [Always-Hidden Sep] <-- [Hidden Icons] <-- [Sep] <-- [Arrow]    |
+-------------------------------------------------------------------+
         ^                                         ^
         | (macOS 27 Direct: Accessibility API)    | (macOS 13-26 / MAS:
         |                                         |  NSStatusItem length
         |                                         |  20pt <-> ~2x width)
+-------------------------------------------------------------------+
| Hidden Bar.app (single AppKit process, no helper daemon)          |
|   AppDelegate -> StatusBarController -> MenuBarEngine             |
|               -> HotKeyRegistry (Carbon via HotKey package)       |
|               -> SMAppService.mainApp (Login Item)                |
+-------------------------------------------------------------------+
```

## Components

```
AppDelegate
  |-- registers default preferences & runs LegacyLoginItem migration
  |-- binds global shortcuts via HotKeyRegistry (Carbon HotKey lib)
  |-- owns StatusBarController
  |     |-- manages NSStatusItem instances (arrow, separator, optional always-hidden)
  |     |-- delegates hiding/showing to MenuBarEngine (via MenuBarEngineFactory)
  |     |     |-- LegacyLengthEngine (macOS 13-26 & all App Store builds)
  |     |     `-- NativeVisibilityEngine (macOS 27+ Direct build only)
  |     |-- auto-hide one-shot Timer (re-arms while pointer is in menu bar band)
  |     |-- opt-in Hover-to-expand (.mouseMoved monitor + 0.5s dwell)
  |     `-- context menu -> PreferencesWindowController
  |-- Direct-build feature controllers (read from MenuBarItemCatalog):
  |     |-- RevealController (RevealGestures + RevealHitTester)
  |     |-- PaletteController (PaletteModel + PaletteRanking + PaletteRevealSession)
  |     |-- ArrivalsController (ArrivalsInbox + PinnedSectionEdits)
  |     `-- PresentationController (PresentationState + DisplayMirroring)
  `-- Preferences (facade enum over UserDefaults)
        `-- posts NotificationCenter (.prefsChanged, .alwayHideToggle) -> observers
```

Key boundaries:
- **`MenuBarEngine` (`hidden/Features/StatusBar/Engine/`):** sole owner of hiding mechanics. `StatusBarController` calls `collapse`, `expand`, `updateAlwaysHiddenSection`, and `invalidateLayout`, and never mutates separator lengths directly.
- **`MenuBarItemCatalog` (`hidden/Features/StatusBar/Layout/`, Direct build):** single reader of menu bar apps and pinned sections; posts `.menuBarCatalogChanged`. Palette, Arrivals, and Presentation all consume this catalog rather than issuing independent Accessibility reads.
- **`PreferencesWindowController` (`hidden/Features/Settings/`, `hidden/Features/About/`):** single programmatic settings window with tabs (General, Appearance, Advanced, About). `SettingsModel.swift` keeps branching logic AppKit-free for unit testing.
- **Test isolation:** test hosts run against an isolated `UserDefaults` suite and skip Sparkle, "Move to Applications", App Store migration prompts, and saved status item positions.

## Data

- **Preferences (`UserDefaults`):** accessed exclusively through `enum Preferences` (`hidden/Common/Preferences.swift`) and keys in `hidden/Extensions/UserDefault+Extension.swift`. Setters write and post `.prefsChanged`. There is no database, file store, or cloud sync.
- **Login item state:** managed by macOS `SMAppService.mainApp` (macOS 13+). Legacy helper migration (`LegacyLoginItem`) runs once and records `legacyLoginItemReset`.
- **Update metadata (Direct build only):** Sparkle reads the public HTTPS appcast from GitHub Releases and verifies EdDSA signatures against `SUPublicEDKey` in `hidden/Info-Direct.plist`. `SUEnableSystemProfiling` stays off.

## Decisions

1. **Two targets, one codebase (Direct vs App Store):** App Store sandboxing forbids Sparkle and the Accessibility reads required on macOS 27. Keeping `HIDDENBAR_NATIVE_VISIBILITY` compile-gated keeps the App Store binary clean of private/unsandboxed code while sharing UI, localization, and tests.
2. **Engine abstraction (`MenuBarEngine`):** isolates the length-inflation trick (`LegacyLengthEngine`, bounded to `max(500, min(widestFrameWidth * 2, 10_000))`) from `NativeVisibilityEngine` so controller logic stays testable without live `NSStatusBar` mutations.
3. **Zero background cost when opt-in features are off:** hover, scroll, shake, palette, and presentation monitors or status items are only installed while their respective preference is enabled.
4. **No external telemetry or network in App Store build:** App Store binary carries zero network entitlement and zero third-party analytics.
