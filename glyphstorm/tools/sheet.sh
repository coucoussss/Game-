#!/bin/sh
# Planche-contact : tools/sheet.sh sortie.jpg colonnes largeur image...
out=$1; cols=$2; w=$3; shift 3
n=$#; i=0; in=""; f=""
for x in "$@"; do in="$in -i $x"; f="$f[$i]scale=$w:-1,setsar=1[v$i];"; i=$((i+1)); done
l=""; j=0; while [ $j -lt $n ]; do l="$l[v$j]"; j=$((j+1)); done
h=$(ffprobe -v error -show_entries stream=height,width -of csv=p=0 $1 | awk -F, -v w=$w '{printf "%d", $2*w/$1}')
lay=""; j=0; while [ $j -lt $n ]; do lay="$lay$( [ $j -gt 0 ] && echo '|')$(( (j%cols)*w ))_$(( (j/cols)*(h+4) ))"; j=$((j+1)); done
ffmpeg -y -loglevel error $in -filter_complex "$f${l}xstack=inputs=$n:layout=$lay:fill=black" -q:v 3 -frames:v 1 "$out"
