#!/usr/bin/env bash
# Baut das Paket lokal mit dem BigWigs-Packager (ohne Upload, ohne Zip).
# Ergebnis: .release/RetailUI, .release/RetailUI_Options usw.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$root/tools/.cache"
mkdir -p "$cache"

if [ ! -f "$cache/release.sh" ]; then
	curl -fsSL -o "$cache/release.sh" \
		https://raw.githubusercontent.com/BigWigsMods/packager/master/release.sh
fi

bash "$cache/release.sh" -d -z -t "$root" -r "$root/.release" "$@"
