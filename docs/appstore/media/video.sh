#!/bin/bash
# video.sh FFMPEG CLIPS LAYERS MUSIC OUT.mp4: the App Store preview from the clips of clean.py (1408x792, 30 frames a second).
# A clip is NAME:first frame:last frame:speed. The clicks come from the logs of the recorder.
set -euo pipefail
FF=$1; RAW=$2; L=$3; MUSIC=$4; OUT=$5
CLIPS=(h1:10:98:1 h1:99:225:1 h2:14:166:1 h3:12:146:1); X=0.3
in=(); g=""; at=0; n=0; clicks=(); cut=(); prev=""
for c in "${CLIPS[@]}"; do IFS=: read -r name a b s <<<"$c"
  in+=(-i "$RAW/$name.mp4"); d=$(awk "BEGIN{print ($b-$a)/30/$s}")
  g+="[$n:v]trim=start_frame=$a:end_frame=$b,setpts=(PTS-STARTPTS)/$s,fps=30,scale=1632:918:flags=lanczos,format=yuva444p[c${n}];"
  g+="[mask${n}]format=gray[m${n}];[c${n}][m${n}]alphamerge[r${n}];[bg${n}][r${n}]overlay=144:138:shortest=1:format=auto,format=yuv420p,fps=30[s${n}];"
  while read -r f w; do [ "$w" = down ] && [ "$f" -ge "$a" ] && [ "$f" -lt "$b" ] && clicks+=("$(awk "BEGIN{print int(($at+($f-$a)/30/$s)*1000)}")"); done <"$RAW/$name.mp4.log"
  if [ $n = 0 ]; then prev=s0; cut=(0); else cut+=("$(awk "BEGIN{print $at+$X/2}")"); g+="[${prev}][s${n}]xfade=transition=fade:duration=$X:offset=${at}[x${n}];"; prev=x$n; fi
  at=$(awk "BEGIN{print $at+$d-$X}"); n=$((n+1)); done
T=$(awk "BEGIN{print $at+$X}"); cut+=(99)
# the headline changes with one clean cut in the middle of the fade
for i in 0 1 2 3; do g+="[${prev}][$((i+4)):v]overlay=0:0:format=auto:enable='gte(t,${cut[$i]})*lt(t,${cut[$((i+1))]})'[h$i];"; prev=h$i; done
g="[8:v]split=4[bg0][bg1][bg2][bg3];[9:v]split=4[mask0][mask1][mask2][mask3];$g"
k=${#clicks[@]}; g+="[11:a]asplit=$k$(for i in $(seq $k); do printf "[k$i]"; done);"
for i in $(seq $k); do g+="[k$i]adelay=${clicks[$((i-1))]}:all=1[l$i];"; done
g+="[10:a]atrim=0:$T,loudnorm=I=-26:TP=-6:LRA=7,aresample=48000,afade=t=in:d=0.8,afade=t=out:st=$(awk "BEGIN{print $T-1.8}"):d=1.8[mu];[mu]$(for i in $(seq $k); do printf "[l$i]"; done)amix=inputs=$((k+1)):normalize=0:duration=first[a]"
for i in 1 2 3 4; do in+=(-loop 1 -framerate 30 -i "$L/cap$i.png"); done
"$FF" -loglevel error -y "${in[@]}" -loop 1 -framerate 30 -i "$L/bg.png" -loop 1 -framerate 30 -i "$L/mask.png" -i "$MUSIC" -i "$L/click.wav" \
  -filter_complex "$g" -map "[${prev}]" -map "[a]" -t "$T" -r 30 -c:v libx264 -profile:v high -level 4.0 -preset slow -b:v 11M -maxrate 12M -bufsize 12M -pix_fmt yuv420p -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
  -c:a aac -b:a 256k -ar 48000 -ac 2 -movflags +faststart -metadata title="Hidden Bar" -metadata comment="Music: Happy Beats / Business Moves Vol. 12 by Sascha Ende, https://ende.app, licence CC BY 4.0, shortened and made quieter" "$OUT"
echo "length $T s, clicks at ${clicks[*]} ms"
