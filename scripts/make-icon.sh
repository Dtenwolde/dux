#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns from the official DuckDB icon in ThirdParty/logo
# (ThirdParty/logo/README.md says where that comes from): the icon as it is, on a plain charcoal
# tile in the shape of macOS app icons; scripts/make-icon.swift has the measures and the reasons.
# The result is committed; run this only when the logo changes.
#
#   scripts/make-icon.sh [sheet.png]     the sheet shows the icon at 16 to 1024 pixels, light and dark
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/duckdb-icon.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
swift "$ROOT/scripts/make-icon.swift" "$ROOT/ThirdParty/logo/DuckDB_icon-darkmode.svg" "$TMP/AppIcon.iconset" ${1:+"$1"}
iconutil -c icns "$TMP/AppIcon.iconset" -o "$ROOT/Resources/AppIcon.icns"
echo "wrote $ROOT/Resources/AppIcon.icns"
