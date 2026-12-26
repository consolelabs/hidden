#!/bin/bash
# lib.sh: the scene for Hidden Bar on macOS 26. Runs in the VM; ax, pt, kb, modes, scroll and curscale are tools of the test VM.
cd ~/med || exit 1; PATH=$HOME/med:$HOME/b3/bin:$PATH; mkdir -p raw ~/med/sp
S() { echo lume | sudo -S -p '' "$@"; }
clock() { S systemsetup -setusingnetworktime off >/dev/null 2>&1; S date 011209412027 >/dev/null; }
desk() { osascript -e 'tell application "System Events" to set picture of every desktop to "'"$HOME"'/med/wall-desk.jpg"'; }
# icon SYMBOL NAME POSITION: one demo icon
icon() { nohup ./DemoIcon "$@" >/dev/null 2>&1 & }
icons() { pkill -x DemoIcon; sleep .3
  icon cloud.fill Weather 200; icon timer Timer 235
  icon bolt.fill Energy 400; icon doc.on.clipboard.fill Clipboard 435; icon cup.and.saucer.fill Coffee 470; icon paintpalette.fill Colours 505; icon camera.fill Camera 540; icon thermometer.medium Heat 575; icon music.note Music 610
  icon shield.lefthalf.filled Shield 740; icon waveform Sound 775; icon globe Network 810; sleep 1; }
# hbar [key value..]: start Hidden Bar with these settings
hbar() { pkill -x "Hidden Bar"; sleep .5; open -g "/Applications/Hidden Bar.app" --args -isShowPreferences NO -isAutoHide NO -alwaysHiddenSectionEnabled YES "-NSStatusItem Preferred Position hiddenbar_expandcollapse" 290 "-NSStatusItem Preferred Position hiddenbar_separate" 320 "-NSStatusItem Preferred Position hiddenbar_terminate" 690 "$@"; sleep 2; }
shot() { sleep ${2:-0.4}; screencapture -x -D 1 ~/med/sp/$1.png; }
gc() { pt glide $1 $2 $3 >/dev/null; sleep .12; pt ${4:-click} $1 $2 >/dev/null; }
roll() { mv -f raw/$1.mp4.on raw/x.old 2>/dev/null; perl -e "alarm 40; exec @ARGV" rec30 $2 raw/$1.mp4 ${3:-0 0 1280 720} 0 & for _ in $(seq 100); do [ -e raw/$1.mp4.on ] && break; sleep .05; done; }
