#!/bin/sh
# Lance Éclaircie sous macOS ou Linux.
set -e
cd "$(dirname "$0")"
if [ ! -e .venv/.pret ]; then
  echo "Première installation..."
  python3 -m venv .venv
  .venv/bin/python -m pip install -q -r requirements.txt
  touch .venv/.pret
fi
exec .venv/bin/python -m eclaircie "$@"
