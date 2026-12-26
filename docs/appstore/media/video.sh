#!/bin/bash
# video.sh FFMPEG CLIPS LAYERS MUSIC OUT.mp4: the App Store preview from the clips of clean.py (1408x792, 30 frames a second)
# and the layers of media.py: scenes.txt and notes.txt there hold the cuts and the times of the labels. Clicks come from the logs of the recorder.
set -euo pipefail
FF=$1; CL=$2; L=$3; MUSIC=$4; OUT=$5; X=0.3
calc() { awk "BEGIN{print $*}"; }
still="loop=loop=-1:size=1,setpts=N/30/TB,fps=30"   # a picture is read once and kept
in=(-i "$L/bg.png" -i "$L/mask.png" -i "$MUSIC" -i "$L/click.wav"); i=4
S=$(wc -l <"$L/scenes.txt" | tr -d ' '); g="[0:v]$still,split=$S"; for ((n = 0; n < S; n++)); do g+="[bg$n]"; done; g+=";[1:v]format=gray,$still,split=$S"; for ((n = 0; n < S; n++)); do g+="[mask$n]"; done; g+=";"
at=0; n=0; clicks=(); starts=(); cuts=()
while read -r name a b x w h; do
  in+=(-i "$CL/$name.mp4"); d=$(calc "($b-$a)/30"); starts+=("$at")
  g+="[$i:v]trim=start_frame=$a:end_frame=$b,setpts=PTS-STARTPTS,fps=30,crop=$w:$h:$x:0,scale=1720:540:flags=lanczos,format=yuva444p[c$n];[c$n][mask$n]alphamerge[r$n];[bg$n][r$n]overlay=100:240:shortest=1:format=auto,format=yuv444p,fps=30[s$n];"
  while read -r f e; do if [ "$e" = down ] && [ "$f" -ge "$a" ] && [ "$f" -lt "$b" ]; then clicks+=("$(calc "int(($at+($f-$a)/30)*1000)")"); fi; done <"$CL/$name.mp4.log"
  if [ $n = 0 ]; then prev=s0; cuts=(0); else cuts+=("$(calc "$at+$X/2")"); g+="[${prev}][s$n]xfade=transition=fade:duration=$X:offset=${at}[x$n];"; prev=x$n; fi
  at=$(calc "$at+$d-$X"); n=$((n + 1)); i=$((i + 1))
done <"$L/scenes.txt"
T=$(calc "$at+$X"); cuts+=(99)
for ((n = 0; n < S; n++)); do in+=(-i "$L/head$((n + 1)).png"); g+="[$i:v]${still}[t$n];[${prev}][t$n]overlay=0:0:format=auto:enable='gte(t,${cuts[$n]})*lt(t,${cuts[$((n + 1))]})'[h$n];"; prev=h$n; i=$((i + 1)); done
while read -r scene file a b x y; do
  a=$(calc "${starts[$((scene - 1))]}+$a"); b=$(calc "${starts[$((scene - 1))]}+$b"); in+=(-i "$L/$file")
  g+="[$i:v]format=rgba,$still,fade=in:st=$a:d=0.12:alpha=1,fade=out:st=$(calc "$b-0.15"):d=0.15:alpha=1[n$i];[${prev}][n$i]overlay=$x:$y:format=auto:enable='between(t,$a,$b)'[o$i];"; prev=o$i; i=$((i + 1))
done <"$L/notes.txt"
g+="[${prev}]format=yuv420p[v];"
k=${#clicks[@]}; g+="[3:a]asplit=$k"; for ((n = 0; n < k; n++)); do g+="[k$n]"; done; g+=";"; for ((n = 0; n < k; n++)); do g+="[k$n]adelay=${clicks[$n]}:all=1[l$n];"; done
g+="[2:a]atrim=0:$T,loudnorm=I=-26:TP=-6:LRA=7,aresample=48000,afade=t=in:d=0.8,afade=t=out:st=$(calc "$T-1.8"):d=1.8[mu];[mu]"; for ((n = 0; n < k; n++)); do g+="[l$n]"; done; g+="amix=inputs=$((k + 1)):normalize=0:duration=first[a]"
"$FF" -loglevel error -y "${in[@]}" -filter_complex "$g" -map "[v]" -map "[a]" -t "$T" -r 30 -c:v libx264 -profile:v high -level 4.0 -preset slow -b:v 11M -maxrate 12M -bufsize 12M -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
  -c:a aac -b:a 256k -ar 48000 -ac 2 -movflags +faststart -metadata title="Hidden Bar" -metadata comment="Music: Happy Beats / Business Moves Vol. 12 by Sascha Ende, https://ende.app, licence CC BY 4.0, shortened and made quieter" "$OUT"
echo "length $T s, clicks at ${clicks[*]} ms"
