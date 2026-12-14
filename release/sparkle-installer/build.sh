#!/usr/bin/env bash
# Builds release/sparkle-installer/main.m with the installer classes of the Sparkle the app is
# built with: the sources of the package checkout (.build/checkouts/Sparkle, or
# .build/<arch>/checkouts/Sparkle), at the version Package.resolved pins, compiled as they are.
#
#   release/sparkle-installer/build.sh <output file>
#
# The flags are the ones of Sparkle's own configuration (Configurations/ConfigCommon.xcconfig),
# read from that file: above all SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME, which decides
# whether an update may give the bundle another file name.
set -euo pipefail
OUT="${1:?usage: build.sh <output file>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
fail() { echo "error: $*" >&2; exit 1; }

SPARKLE=""
for candidate in "$ROOT/.build/checkouts/Sparkle" "$ROOT/.build/$(uname -m)/checkouts/Sparkle" "$ROOT/.build/arm64/checkouts/Sparkle"; do
  if [ -f "$candidate/Autoupdate/SUInstaller.m" ]; then SPARKLE="$candidate"; break; fi
done
[ -n "$SPARKLE" ] || fail "no Sparkle checkout under .build: run swift build first"
PINNED="$(/usr/bin/python3 -I -c 'import json,sys; print(next(p["state"]["revision"] for p in json.load(open(sys.argv[1]))["pins"] if p["identity"] == "sparkle"))' "$ROOT/Package.resolved")"
[ "$(git -C "$SPARKLE" rev-parse HEAD)" = "$PINNED" ] || fail "$SPARKLE is not at the revision Package.resolved pins ($PINNED)"

CONFIG="$SPARKLE/Configurations/ConfigCommon.xcconfig"
setting() { sed -n "s/^$1 = \([^ ]*\).*/\1/p" "$CONFIG" | head -1; }
NORMALIZE="$(setting SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME)"
[ -n "$NORMALIZE" ] || fail "$CONFIG does not say SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME"

mkdir -p "$(dirname "$OUT")"
clang -fobjc-arc -fmodules -O1 -w \
  "-DSPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME=$NORMALIZE" \
  -DSPARKLE_BUILD_PACKAGE_SUPPORT=0 -DSPARKLE_BUILD_LEGACY_DSA_SUPPORT=0 -DSPARKLE_BUILD_UI_BITS=0 \
  '-DSPU_OBJC_DIRECT=__attribute__((objc_direct))' '-DSPU_OBJC_DIRECT_MEMBERS=__attribute__((objc_direct_members))' \
  '-DSPARKLE_BUNDLE_IDENTIFIER="org.sparkle-project.Sparkle"' '-DSPARKLE_RELAUNCH_TOOL_NAME="Autoupdate"' \
  -I "$SPARKLE" -I "$SPARKLE/Sparkle" -I "$SPARKLE/Autoupdate" \
  "$HERE/main.m" \
  "$SPARKLE/Autoupdate/SUInstaller.m" "$SPARKLE/Autoupdate/SUPlainInstaller.m" "$SPARKLE/Autoupdate/SUCodeSigningVerifier.m" \
  "$SPARKLE/Sparkle/SUFileManager.m" "$SPARKLE/Sparkle/SUHost.m" "$SPARKLE/Sparkle/SULog.m" "$SPARKLE/Sparkle/SULog+NSError.m" \
  "$SPARKLE/Sparkle/SUConstants.m" "$SPARKLE/Sparkle/SUStandardVersionComparator.m" "$SPARKLE/Sparkle/SUNormalization.m" \
  "$SPARKLE/Sparkle/SUOperatingSystem.m" "$SPARKLE/Sparkle/SUSignatures.m" \
  -framework Foundation -framework Security \
  -o "$OUT" 2>"$OUT.log" || { cat "$OUT.log" >&2; fail "the Sparkle sources did not compile"; }
rm -f "$OUT.log"
echo "sparkle-installer: $OUT, from Sparkle $(setting SPARKLE_VERSION_MAJOR).$(setting SPARKLE_VERSION_MINOR).$(setting SPARKLE_VERSION_PATCH) (${PINNED:0:10}), SPARKLE_NORMALIZE_INSTALLED_APPLICATION_NAME=$NORMALIZE"
