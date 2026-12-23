#!/bin/bash
# Vidéos de présentation complètes (≈ 19 s, sans son) : tools/video.sh <dossier de travail>
set -e
W=$1; cd "$(dirname "$0")/.."; mkdir -p release
for s in a c b d; do printf '%s\n' "l $s 1920 1080" "p $s 1080 1620"; done |
  xargs -P 3 -L 1 bash -c 'node tools/video.mjs "'"$W"'/$0" "$1" "$2" "$3" 1.5'
make() { # dossier, couverture, largeur, hauteur, sortie
  ls "$W/$1"/[abcd]*.jpg | sed "s/.*/file '&'\nduration 0.033333/" > "$W/$1.txt"
  # La première image est la couverture, tenue 0,6 s puis fondue.
  ffmpeg -y -loglevel error -loop 1 -framerate 30 -t 0.9 -i "$2" -f concat -safe 0 -i "$W/$1.txt" -filter_complex \
    "[0]scale=$3:$4:force_original_aspect_ratio=increase,crop=$3:$4,setsar=1,fps=30,format=yuv420p[a];[1]scale=$3:$4,setsar=1,fps=30,format=yuv420p[b];[a][b]xfade=duration=0.3:offset=0.6" \
    -an -c:v libx264 -preset medium -crf 23 -maxrate 9M -bufsize 14M -pix_fmt yuv420p -movflags +faststart "$5"
}
make l release/cover-1920x1080.png 1920 1080 release/video-landscape-1920x1080.mp4
make p release/cover-800x1200.png 1080 1620 release/video-portrait-1080x1620.mp4
