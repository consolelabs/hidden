# Verification: Spanish (es) translation

Adds `hidden/es.lproj` (all 302 `Localizable.strings` keys and the 11 app menu strings in `Main.strings`) and registers `es` in the Xcode project the same way ko was registered in #634. The Spanish is written for Spain, with the terms macOS itself uses in Spanish. `LocaleCoverageTests.sameInLocale` gets an `es` entry for General, Visible and Chevron, which read the same in Spanish. The check below compares es with en the way `LocaleCoverageTests` does: the same keys, the same format specifiers and `\n` count for every key, and no value left as the English text outside that allow-list.

## Green run

Command: plutil -lint hidden/es.lproj/*.strings
Exit: 0
Output:
hidden/es.lproj/Localizable.strings: OK
hidden/es.lproj/Main.strings: OK
Verdict: PASS

Command: python3 -c 'import json,re,subprocess as s;L=lambda l:json.loads(s.run(["plutil","-convert","json","-o","-","hidden/"+l+".lproj/Localizable.strings"],capture_output=True,check=True).stdout);t=re.compile(r"%(?:\d+\$)?(?:l|ll)?[@dDiufsScC%]|\n");c=lambda v:sorted(t.findall(v));ok={"macOS","Wi-Fi","Mac App Store","OK","General","Visible","Chevron"};en,es=L("en"),L("es");bad=sorted(set(en)^set(es))+[k for k in en if k in es and (c(en[k])!=c(es[k]) or (en[k]==es[k] and k not in ok))];print("en keys",len(en),"es keys",len(es),"mismatches",len(bad));[print("  mismatch:",repr(k)[:60]) for k in bad[:5]];raise SystemExit(1 if bad else 0)'
Exit: 0
Output:
en keys 302 es keys 302 mismatches 0
Verdict: PASS

Command: xcodebuild build -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug -derivedDataPath <scratch folder outside the repo> CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=""
Exit: 0
Output (last line of the build, then the es files in the built app's Contents/Resources):
** BUILD SUCCEEDED **
es.lproj/Localizable.strings
es.lproj/Main.strings
Verdict: PASS

## Negative control

Each break is one edit to `hidden/es.lproj/Localizable.strings`, run through `scripts/negative-control.sh` (green, break, red, restore, green; it exited 0 each time). The test command is the python3 command above.

Command: bash scripts/negative-control.sh "<the python3 command above>" "sed -i.bak 's/\"También lo usa %@\"/\"También lo usa\"/' hidden/es.lproj/Localizable.strings"
Exit: 0
Output:
en keys 302 es keys 302 mismatches 1
  mismatch: 'Also used by %@'
Verdict: RED, as expected

Command: bash scripts/negative-control.sh "<the python3 command above>" "sed -i.bak '/^\"Ignore drags\" = /d' hidden/es.lproj/Localizable.strings"
Exit: 0
Output:
en keys 302 es keys 301 mismatches 1
  mismatch: 'Ignore drags'
Verdict: RED, as expected

Command: bash scripts/negative-control.sh "<the python3 command above>" "sed -i.bak 's/\"Ajustes restaurados: %d\"/\"Settings restored: %d\"/' hidden/es.lproj/Localizable.strings"
Exit: 0
Output:
en keys 302 es keys 302 mismatches 1
  mismatch: 'Settings restored: %d'
Verdict: RED, as expected

Restored after each break; the green run above is the run after the restore.

## Not proven

- `LocaleCoverageTests` itself did not run here: it lives in the app-hosted `HiddenTests`, which AGENTS.md keeps off a live host. CI runs both schemes.
- The screenshots in `docs/verification/es-localization/` (General, light and dark) come from Hidden Bar 1.14.0 (direct build) on macOS 27.3, copied into /Applications with this branch's `es.lproj` added and signed ad hoc, then opened with `-AppleLanguages "(es)"`. They are not from a build of this branch; the strings are the same files. The Accessibility card shows because the ad hoc copy does not carry the original app's Accessibility grant.
- About ten names are still English in the Spanish UI because the code does not localize them (for example Focus, Siri and Now Playing in `NativeVisibilityEngine.swift` and `PaletteModel.swift`, and Unknown in `NotchOverflowController.swift`). Out of scope for a translation PR.
