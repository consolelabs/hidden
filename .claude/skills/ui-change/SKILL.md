---
name: ui-change
description: Change what a screen or page shows. Use when touching UI code, layout, copy, or visual assets. Covers design source, before/after screens, and proof.
---

# Change the UI

Run from repo root; rules live in `AGENTS.md`.

1. Read `docs/product/design/` (guideline and canvas) first; update the guideline in the same PR if changing a design rule.
2. Start the UI locally (TODO: repo start command) and capture before screenshots of each affected screen.
3. Make the change (one screen state per commit where practical), then capture matching after screenshots.
4. Keep evidence in the PR (VER-04): changed golden tests suffice; otherwise commit screens under `docs/verification/<slug>/` and link by head commit SHA (`.../blob/<sha>/docs/verification/<slug>/<file>.png?raw=true`), never a side branch.
5. Add `docs/verification/<slug>.md` with green run and negative control (VER-02, VER-03), then finish with `ship-pr`.
