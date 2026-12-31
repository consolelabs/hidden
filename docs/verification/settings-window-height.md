# Verification: the Settings window can be dragged taller

The user can drag the height of the Settings window. The height is stored in `settingsWindowHeight`, holds for every tab and after a restart, and is limited to the screen the window is on. Until the window is dragged it is as tall as before: its pane, up to 720 pt, or the screen when that is smaller. That is also the smallest it gets. The list on the Icons tab, 360 pt before, takes the new height up to its last row. The width stays fixed.

## Not proven

- The tests and the negative control: not run on a Mac yet, CI of this pull request runs them first.
- The live window (drag, restart, two displays, light and dark, a long language): not run yet.
