#!/usr/bin/env bash
# Découpe build/Univers-Backrooms-Windows.zip en morceaux de 7 Mo (limite de l'outil d'envoi Drive)
# et génère RECOLLER.cmd + LIS-MOI.txt adaptés (nombre de morceaux, taille, SHA-256, titre).
# Usage : ./make_parts.sh "titre de la version"
set -euo pipefail
cd "$(dirname "$0")"
TITLE="${1:-version du $(date +%d/%m/%Y)}"
ZIP=build/Univers-Backrooms-Windows.zip
P=build/parts
rm -rf "$P" && mkdir -p "$P"
split -b 7000000 -d -a 3 --numeric-suffixes=1 "$ZIP" "$P/Univers-Backrooms-Windows.zip."
COUNT=$(ls "$P" | wc -l)
LAST=$(stat -c %s "$(ls -1 "$P"/* | tail -1)")
SHA=$(sha256sum "$ZIP" | cut -d' ' -f1)
MB=$(( $(stat -c %s "$ZIP") / 1000000 ))
python3 -I - "$COUNT" "$LAST" "$SHA" "$MB" "$TITLE" <<'PY'
import re, sys
count, last, sha, mb, title = sys.argv[1:6]
s = open("distribution/RECOLLER.cmd", encoding="utf-8").read()
s = re.sub(r"\$Count  = \d+", "$Count  = " + count, s)
s = re.sub(r"\$Last   = \d+", "$Last   = " + last, s)
s = re.sub(r"\$Sha    = '[0-9A-Fa-f]+'", "$Sha    = '" + sha.upper() + "'", s)
open("build/parts/RECOLLER.cmd", "w", encoding="utf-8", newline="\r\n").write(s.replace("\r\n", "\n"))
t = open("distribution/LIS-MOI.txt", encoding="utf-8").read().replace("\r\n", "\n")
t = re.sub(r"^UNIVERS BACKROOMS - .*$", "UNIVERS BACKROOMS - " + title + " (Windows 64 bits)", t, count=1, flags=re.M)
t = re.sub(r"\(\d+ Mo\) est découpé en \d+ morceaux", "(" + mb + " Mo) est découpé en " + count + " morceaux", t)
t = re.sub(r"retrouve les \d+ morceaux", "retrouve les " + count + " morceaux", t)
t = re.sub(r"SHA-256 attendu : [0-9a-f]+", "SHA-256 attendu : " + sha, t)
open("build/parts/LIS-MOI.txt", "w", encoding="utf-8", newline="\r\n").write(t)
PY
(cd "$P" && sha256sum * > ../parts.sha256)
echo "$COUNT morceaux, dernier $LAST octets, SHA-256 $SHA"
