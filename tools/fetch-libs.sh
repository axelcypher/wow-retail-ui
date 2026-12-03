#!/usr/bin/env bash
# Holt die Bibliotheken für die lokale Entwicklung in die Libs-Ordner der Addons.
# Entspricht den externals in .pkgmeta; beide Stellen zusammen ändern.
#
#   tools/fetch-libs.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

# Neuester Release-Tag eines Repos (wie "tag: latest" im Packager)
latest_tag() {
	git ls-remote --tags --refs --sort=-v:refname "$1" "${2:-*}" | head -n 1 | sed 's#.*refs/tags/##'
}

ace3_url="https://github.com/WoWUIDev/Ace3"
tag="$(latest_tag "$ace3_url" 'Release-r*')"
if [ -z "$tag" ]; then
	echo "Konnte keinen Ace3-Release-Tag finden." >&2
	exit 1
fi
echo "Ace3 $tag"
for addon in RetailUI RetailUI_Options; do
	target="$root/$addon/Libs/Ace3"
	rm -rf "$target"
	git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" "$ace3_url" "$target"
	rm -rf "$target/.git" "$target/tests"
	echo "  -> $addon/Libs/Ace3"
done

# LibEditMode: Edit-Mode-Anbindung der eigenen Elemente (Kern, Core/Positions.lua). Lizenz
# (LICENSE.txt) muss mitkommen; Tests und Hilfsskripte dürfen laut Lizenz entfernt werden.
lem_url="https://github.com/p3lim-wow/LibEditMode"
lem_tag="$(latest_tag "$lem_url")"
target="$root/RetailUI/Libs/LibEditMode"
rm -rf "$target"
git -c advice.detachedHead=false clone --quiet --depth 1 ${lem_tag:+--branch "$lem_tag"} "$lem_url" "$target"
echo "LibEditMode ${lem_tag:-$(git -C "$target" log -1 --format='%h %cs')}"
rm -rf "$target/.git" "$target/.github" "$target/tests" "$target/utils"
echo "  -> RetailUI/Libs/LibEditMode"
