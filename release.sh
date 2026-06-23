#!/usr/bin/env bash
#
# release.sh — build, package, and publish a Gauge release.
#
# This repo IS Gauge (no upstream history to scrub), so this just builds the
# release binary, assembles + ad-hoc-signs Gauge.app, makes a .dmg, then tags
# the current commit and attaches the dmg to a GitHub release.
#
# Version comes from packaging/Gauge-Info.plist (CFBundleShortVersionString).
# To cut a release: bump that plist, commit, push, then run this.
#
# Usage:
#   ./release.sh                 # release HEAD at the plist's version
#   ./release.sh 0.2.0           # same, but assert plist version == 0.2.0
#   ./release.sh --yes           # skip the confirm prompt
#   ./release.sh --dry-run       # build + package only; no tag, no release
#
set -euo pipefail

PRODUCT="Gauge"
APP="Gauge.app"
PLIST_SRC="packaging/Gauge-Info.plist"

cd "$(dirname "${BASH_SOURCE[0]}")"

EXPECT_VERSION=""
ASSUME_YES=0
DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    -y|--yes)  ASSUME_YES=1 ;;
    --dry-run) DRY_RUN=1 ;;
    -*)        echo "unknown flag: $arg" >&2; exit 2 ;;
    *)         EXPECT_VERSION="$arg" ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }

# ---- preflight ----------------------------------------------------------------
command -v swift   >/dev/null || die "swift not found"
command -v hdiutil >/dev/null || die "hdiutil not found (macOS only)"
[ -f "$PLIST_SRC" ] || die "missing $PLIST_SRC"
if [ "$DRY_RUN" = 0 ]; then
  command -v gh >/dev/null || die "gh (GitHub CLI) not found"
  gh auth status >/dev/null 2>&1 || die "gh not authenticated. run: gh auth login"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || \
    die "uncommitted changes. commit + push them first."
fi

# ---- version ------------------------------------------------------------------
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST_SRC")"
[ -n "$VERSION" ] || die "could not read version from $PLIST_SRC"
if [ -n "$EXPECT_VERSION" ] && [ "$EXPECT_VERSION" != "$VERSION" ]; then
  die "version mismatch: $PLIST_SRC says $VERSION but you passed $EXPECT_VERSION."
fi
DMG="$PRODUCT-$VERSION.dmg"
TAG="v$VERSION"

echo "──────────────────────────────────────────────"
echo " release: $TAG   asset: $DMG"
[ "$DRY_RUN" = 1 ] && echo " mode:    DRY RUN (build + package only)"
echo "──────────────────────────────────────────────"

if [ "$DRY_RUN" = 0 ] && [ "$ASSUME_YES" = 0 ]; then
  read -r -p "Proceed? [y/N] " ans
  case "$ans" in [yY]|[yY][eE][sS]) ;; *) echo "aborted."; exit 0 ;; esac
fi

# ---- build --------------------------------------------------------------------
echo "==> swift build -c release --product $PRODUCT"
swift build -c release --product "$PRODUCT"
BIN=".build/release/$PRODUCT"
[ -x "$BIN" ] || die "build produced no binary at $BIN"

# ---- assemble app bundle (fresh) ----------------------------------------------
echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$PLIST_SRC" "$APP/Contents/Info.plist"
cp "$BIN" "$APP/Contents/MacOS/$PRODUCT"
chmod +x "$APP/Contents/MacOS/$PRODUCT"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose "$APP" >/dev/null 2>&1 || die "codesign verify failed"
echo "    signed (ad-hoc)"

# ---- build dmg ----------------------------------------------------------------
echo "==> building $DMG"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$PRODUCT" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "    $(ls -lh "$DMG" | awk '{print $5}') -> $DMG"

if [ "$DRY_RUN" = 1 ]; then
  echo "dry run complete: built $APP and $DMG. nothing published."
  exit 0
fi

# ---- tag + GitHub release -----------------------------------------------------
echo "==> tagging $TAG and creating GitHub release"
git tag -f "$TAG"
git push -f origin "$TAG"
if gh release view "$TAG" >/dev/null 2>&1; then
  gh release upload "$TAG" "$DMG" --clobber
else
  gh release create "$TAG" "$DMG" --title "$PRODUCT $VERSION" --generate-notes
fi
echo "done: $TAG published with $DMG"
