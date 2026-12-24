#!/usr/bin/env bash
# Monte les vidéos de présentation (sans son) à partir des images de tools/video.mjs : tools/video.sh <dossier>
# <dossier>/v{a,e,b,c,d} : 1280x720 ; <dossier>/p{a,e,d} : 540x810.
set -euo pipefail
W=$1; cd "$(dirname "$0")/.."
make() { # préfixe, plans, largeur, hauteur, couverture, sortie
  : > "$W/$1.txt"; for s in $2; do ls "$W/$1$s"/*.jpg | sed "s/.*/file '&'\nduration 0.033333/" >> "$W/$1.txt"; done
  # Première image : la couverture, tenue 0,6 s puis fondue.
  ffmpeg -v error -y -loop 1 -framerate 30 -t 0.9 -i "release/$5" -f concat -safe 0 -i "$W/$1.txt" -filter_complex \
    "[0]scale=$3:$4,setsar=1,format=yuv420p,fps=30,settb=1/30[c];[1]scale=$3:$4:flags=lanczos,unsharp=5:5:0.4,setsar=1,format=yuv420p,fps=30,settb=1/30[g];[c][g]xfade=duration=0.3:offset=0.6[v]" \
    -map "[v]" -c:v libx264 -preset medium -crf 18 -maxrate 18M -bufsize 30M -movflags +faststart "release/$6"
}
make v "a e b c d" 1920 1080 cover-1920x1080.png video-landscape-1920x1080.mp4
make p "a e d" 1080 1620 cover-800x1200.png video-portrait-1080x1620.mp4
ls -l release/*.mp4
