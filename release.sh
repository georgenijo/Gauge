#!/usr/bin/env bash
#
# release.sh — build, package, and publish a Gauge release.
#
# This repo IS Gauge (no upstream history to scrub), so this builds the release
# binary, assembles Gauge.app, Developer-ID signs it with a hardened runtime,
# makes a .dmg, notarizes + staples the dmg, then tags the current commit and
# attaches the dmg to a GitHub release.
#
# Notarization is what removes the "Apple cannot verify Gauge is free of
# malware" Gatekeeper warning. It requires a paid Apple Developer account with:
#   - a "Developer ID Application" certificate in your login keychain
#       (Keychain Access CSR -> developer.apple.com -> download .cer -> install)
#   - a stored notarytool credential profile (default name: gauge-notary):
#       xcrun notarytool store-credentials gauge-notary \
#         --apple-id <id> --team-id <team> --password <app-specific-password>
# Override the identity / profile via env: SIGN_IDENTITY=..., NOTARY_PROFILE=...
#
# Version comes from packaging/Gauge-Info.plist (CFBundleShortVersionString).
# To cut a release: bump that plist, commit, push, then run this.
#
# Usage:
#   ./release.sh                 # release HEAD at the plist's version
#   ./release.sh 0.2.0           # same, but assert plist version == 0.2.0
#   ./release.sh --yes           # skip the confirm prompt
#   ./release.sh --dry-run       # build + package + sign + notarize; no tag/release
#
set -euo pipefail

PRODUCT="Gauge"
APP="Gauge.app"
PLIST_SRC="packaging/Gauge-Info.plist"
NOTARY_PROFILE="${NOTARY_PROFILE:-gauge-notary}"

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
command -v xcrun   >/dev/null || die "xcrun not found (install Xcode/CLT)"
[ -f "$PLIST_SRC" ] || die "missing $PLIST_SRC"

# Signing identity: prefer an explicit SIGN_IDENTITY, else auto-detect the first
# "Developer ID Application" cert. Ad-hoc is no longer accepted — it cannot be
# notarized and produces the Gatekeeper malware warning.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -o '"Developer ID Application:.*"' | head -1 | tr -d '"')"
fi
[ -n "$SIGN_IDENTITY" ] || die "no 'Developer ID Application' cert found. \
Create one (Keychain Access CSR -> developer.apple.com -> install .cer) or set SIGN_IDENTITY."

# Notary credential profile must exist for submit to work.
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 || \
  die "notary profile '$NOTARY_PROFILE' not set up. run: \
xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <id> --team-id <team>"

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
# Developer ID sign with a hardened runtime + secure timestamp (both required
# for notarization). --options runtime enables the hardened runtime.
codesign --force --options runtime --timestamp \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP" >/dev/null 2>&1 || die "codesign verify failed"
echo "    signed: $SIGN_IDENTITY"

# ---- notarize + staple the app ------------------------------------------------
# Notarize the app itself (via a zip) and staple the ticket, so the copy a user
# drags to /Applications validates with Gatekeeper even offline.
echo "==> notarizing $APP (a few minutes)"
APP_ZIP="$(mktemp -d)/$PRODUCT.zip"
ditto -c -k --keepParent "$APP" "$APP_ZIP"
xcrun notarytool submit "$APP_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait \
  || die "app notarization failed. inspect: xcrun notarytool log <id> --keychain-profile $NOTARY_PROFILE"
rm -f "$APP_ZIP"
xcrun stapler staple "$APP" || die "stapler (app) failed"
xcrun stapler validate "$APP" >/dev/null 2>&1 || die "staple validate (app) failed"
echo "    app notarized + stapled"

# ---- build dmg ----------------------------------------------------------------
echo "==> building $DMG"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$PRODUCT" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "    $(ls -lh "$DMG" | awk '{print $5}') -> $DMG"

# Sign the dmg itself (Developer ID + timestamp) so it carries a primary
# signature; combined with notarization below, `spctl -t open` accepts it.
echo "==> signing $DMG"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"

# ---- notarize + staple the dmg ------------------------------------------------
# The app inside is already notarized + stapled; notarizing the dmg container
# too means the download itself clears Gatekeeper offline. Together they kill
# the "Apple cannot verify ..." warning for anyone who downloads it.
echo "==> notarizing $DMG (a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait \
  || die "dmg notarization failed. inspect: xcrun notarytool log <submission-id> --keychain-profile $NOTARY_PROFILE"
echo "==> stapling ticket"
xcrun stapler staple "$DMG" || die "stapler (dmg) failed"
xcrun stapler validate "$DMG" >/dev/null 2>&1 || die "staple validate (dmg) failed"
spctl --assess --type open --context context:primary-signature "$DMG" 2>&1 | sed 's/^/    /' || true
echo "    notarized + stapled"

if [ "$DRY_RUN" = 1 ]; then
  echo "dry run complete: built, signed, notarized + stapled $APP and $DMG. nothing published."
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
