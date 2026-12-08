# Menu bar performance (Direct / native visibility)

How to measure collapse and Accessibility inventory cost on a development build.

## Instruments (signposts)

Subsystem: `com.dwarvesv.minimalbar`, category: `MenuBar`.

| Interval name       | Meaning |
|---------------------|---------|
| `collapse`          | User or auto collapse from `NativeVisibilityEngine.collapse()` through activation completion. |
| `layout_read`       | Unrestricted layout read in `withLayout` until inventory is applied (label `full` or `partial(N)`). |
| `inventory_walk`    | Background AX walk in `AccessibilityMenuBarInventory` (label `full` or `partial`, app count in message). |

1. Open **Instruments → os_signpost** (or Points of Interest).
2. Filter subsystem `com.dwarvesv.minimalbar`.
3. Collapse and expand the bar a few times; compare first collapse (often full inventory) vs second (cached layout).

## What the engine already avoids

- **Second collapse** with trusted pins / section memory + unchanged MenuBarAgent status keys → no full inventory.
- **Partial inventory** when only new status bundles or system-item proof is needed.
- **Coalesced snapshots** — concurrent `snapshot` calls share one walk; partial waiters on a full walk get filtered results.
- **Same-turn batching** — snapshot requests on the main queue in one turn merge partial scopes into one walk.
- **Display change** — invalidates frame cache and system visibility TTL; section tables stay.
- **Expand overflow check** — apps missing from MenuBarAgent skip AX; only on-bar candidates are scanned.

## Remaining hard costs

- First unrestricted inventory walk per session (~1s with many apps).
- Inventory while icons are hidden (stale positions) — avoided by design; hold uses cache.
- `CFPreferencesAppSynchronize` when writing MenuBarAgent still follows system semantics; updates use `writeAgentUpdates` diffs.