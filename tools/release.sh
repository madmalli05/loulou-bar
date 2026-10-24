#!/bin/bash
# tools/release.sh -- publish a LoulouBar release; her Mac installs it by itself (src/Updater.swift).
#
#   bash tools/release.sh <version> "<notes>" [--prerelease] [--dry-run]
#
# Runs on Ahmad's Mac, in the canonical checkout. Refuses unless: the version looks like 1.45 / 1.45.1, it is greater
# than the latest vX.Y tag, VERSION already says it, the tree is clean and the branch is main. Then: build.sh; refuses
# a build that is not signed by his identity (that also catches build.sh's ad-hoc fallback, which her Mac would
# refuse); packs LoulouBar-v<ver>.tar.gz and LoulouBar-v<ver>.tar.gz.sha256; checks that tarball the way the app
# will (checksum, gzip, unpacked size, a tar whose first entry is LoulouBar.app, one LoulouBar.app, signature, the
# version in its Info.plist); tags v<ver> (annotated), pushes the tag and creates the GitHub release with both files.
#   --prerelease  a GitHub prerelease: releases/latest skips prereleases, so it never reaches her Mac
#   --dry-run     everything except the tag and the release (nothing is created, pushed or published)
# If the push or the release fails after the tag was made, run the same command again: it carries on from the tag.
set -euo pipefail

REQ='identifier "ca.loulou.touchbar" and certificate root = H"4d6cdd609a0571520edb643aac8f41d42d76638d"'
REPO="madmalli05/loulou-bar"
VERSION_RE='^[0-9]+(\.[0-9]+){1,3}$'
MAX_BYTES=$((50 * 1024 * 1024))
MAX_UNPACKED=$((200 * 1024 * 1024))      # UpdateRules.maxUnpacked

die() { echo "release: $*" >&2; exit 1; }
usage() { echo "usage: bash tools/release.sh <version> \"<notes>\" [--prerelease] [--dry-run]" >&2; exit 2; }

VER="" NOTES="" HAVE_NOTES=0 PRE=0 DRY=0
for a in "$@"; do
  case "$a" in
    --prerelease) PRE=1 ;;
    --dry-run) DRY=1 ;;
    --*) die "unknown option $a" ;;
    *) if [ -z "$VER" ]; then VER="$a"
       elif [ $HAVE_NOTES = 0 ]; then NOTES="$a"; HAVE_NOTES=1
       else usage; fi ;;
  esac
done
[ -n "$VER" ] && [ $HAVE_NOTES = 1 ] && [ -n "$NOTES" ] || usage

# numeric compare, missing parts are 0 (the app's own rule): prints -1, 0 or 1
vercmp() {
  local IFS=.
  local -a a=($1) b=($2)
  local i x y
  for i in 0 1 2 3; do
    x=$((10#${a[i]:-0})); y=$((10#${b[i]:-0}))
    if [ $x -lt $y ]; then echo -1; return; fi
    if [ $x -gt $y ]; then echo 1; return; fi
  done
  echo 0
}

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
cd "$ROOT"

# ---- refuse unless ---------------------------------------------------------------------------------------------
[[ $VER =~ $VERSION_RE ]] || die "the version must look like 1.45 or 1.45.1 (got '$VER')"

LATEST=""
while read -r t; do
  v="${t#v}"
  [[ $t == v* && $v =~ $VERSION_RE ]] || continue
  if [ -z "$LATEST" ] || [ "$(vercmp "$v" "$LATEST")" = 1 ]; then LATEST="$v"; fi
done < <(git tag --list 'v*')
RESUME=0
if [ -n "$LATEST" ] && [ "$(vercmp "$VER" "$LATEST")" != 1 ]; then
  # the same command again after a failed push or release: the tag is there, on this very commit
  if [ "$VER" = "$LATEST" ] && [ "$(git rev-parse "v$VER^{commit}")" = "$(git rev-parse HEAD)" ]; then
    RESUME=1
    echo "release: v$VER is already tagged on this commit: carrying on from the tag"
  else
    die "v$VER is not greater than the latest tag v$LATEST"
  fi
fi

FILE_VER="$(tr -d '[:space:]' < VERSION)"
[ "$FILE_VER" = "$VER" ] || die "VERSION says $FILE_VER: set it to $VER and commit that first"
[ -z "$(git status --porcelain)" ] || die "the tree is not clean (commit or stash first)"
BRANCH="$(git symbolic-ref --short -q HEAD || true)"
[ "$BRANCH" = "main" ] || die "releases come from main (this is '${BRANCH:-a detached HEAD}')"
if [ $DRY = 0 ]; then
  gh auth status >/dev/null 2>&1 || die "gh is not signed in (gh auth login)"
fi

# ---- build, and refuse anything her Mac would refuse -----------------------------------------------------------
bash build.sh
codesign --verify --deep --strict -R "=$REQ" LoulouBar.app \
  || die "LoulouBar.app is not signed by Ahmad's identity (build.sh's ad-hoc fallback?): her Mac would refuse it"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' LoulouBar.app/Contents/Info.plist)" = "ca.loulou.touchbar" ] \
  || die "the built app is not ca.loulou.touchbar"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' LoulouBar.app/Contents/Info.plist)" = "$VER" ] \
  || die "the built app is not v$VER"

# ---- pack ------------------------------------------------------------------------------------------------------
TAR="LoulouBar-v$VER.tar.gz"
SUM="$TAR.sha256"
rm -f "$TAR" "$SUM"
# one top-level entry, LoulouBar.app, and no AppleDouble, extended-attribute, ACL or flag baggage
COPYFILE_DISABLE=1 tar --no-mac-metadata --no-xattrs --no-acls --no-fflags -czf "$TAR" LoulouBar.app
HASH="$(shasum -a 256 "$TAR" | cut -d' ' -f1)"
printf '%s  %s\n' "$HASH" "$TAR" > "$SUM"

# ---- check the tarball the way the app will --------------------------------------------------------------------
SIZE="$(stat -f %z "$TAR")"
[ "$SIZE" -le $MAX_BYTES ] || die "$TAR is $SIZE bytes: the app refuses anything over 50 MB"
CHECK="$(mktemp -d "${TMPDIR:-/tmp}/loulou-release.XXXXXX")"
trap 'rm -rf "$CHECK"' EXIT
[ "$(shasum -a 256 "$TAR" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$SUM")" ] || die "the .sha256 does not match"
# the app gunzips under a cap and only then runs tar on the plain tar (Updater.swift, UpdateRules.gunzip/isAppTar)
[ "$(head -c 3 "$TAR" | xxd -p)" = "1f8b08" ] || die "$TAR is not gzip: the app would refuse it"
gzip -dc "$TAR" > "$CHECK/payload.tar"
UNPACKED="$(stat -f %z "$CHECK/payload.tar")"
[ "$UNPACKED" -le $MAX_UNPACKED ] || die "$TAR unpacks to $UNPACKED bytes: the app refuses anything over 200 MB"
FIRST="$(head -c 23 "$CHECK/payload.tar" | tr -d '\0')"
MAGIC="$(dd if="$CHECK/payload.tar" bs=1 skip=257 count=5 2>/dev/null)"
[[ $MAGIC == ustar && ( $FIRST == LoulouBar.app* || $FIRST == PaxHeader/LoulouBar.app* ) ]] \
  || die "$TAR does not start with LoulouBar.app: the app would refuse it"
mkdir "$CHECK/x"
tar -xf "$CHECK/payload.tar" -C "$CHECK/x" --no-same-owner --no-acls --no-fflags --no-xattrs --no-mac-metadata
[ "$(ls -A "$CHECK/x")" = "LoulouBar.app" ] || die "$TAR must hold exactly LoulouBar.app"
[ -d "$CHECK/x/LoulouBar.app" ] && [ ! -L "$CHECK/x/LoulouBar.app" ] || die "LoulouBar.app in $TAR is not a real folder"
codesign --verify --deep --strict -R "=$REQ" "$CHECK/x/LoulouBar.app" || die "the app in $TAR does not verify"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$CHECK/x/LoulouBar.app/Contents/Info.plist")" = "$VER" ] \
  || die "the app in $TAR is not v$VER"
echo "release: $TAR ($SIZE bytes, $UNPACKED unpacked) verified: sha256 $HASH"

# ---- publish ---------------------------------------------------------------------------------------------------
PRE_FLAG=""
[ $PRE = 1 ] && PRE_FLAG="--prerelease"
if [ $DRY = 1 ]; then
  echo "release: dry run, stopping before publishing. It would run:"
  [ $RESUME = 1 ] || echo "  git tag -a v$VER -m v$VER"
  echo "  git push origin refs/tags/v$VER"
  echo "  gh release create v$VER $TAR $SUM --repo $REPO --title v$VER --notes <notes> --verify-tag $PRE_FLAG"
  exit 0
fi
if [ "$(git rev-parse HEAD)" != "$(git rev-parse -q --verify origin/main || true)" ]; then
  echo "release: note: main is not pushed (or not fetched); the tag push carries the commit anyway"
fi
[ $RESUME = 1 ] || git tag -a "v$VER" -m "v$VER"
git push origin "refs/tags/v$VER"
if [ $PRE = 1 ]; then
  gh release create "v$VER" "$TAR" "$SUM" --repo "$REPO" --title "v$VER" --notes "$NOTES" --verify-tag --prerelease
else
  gh release create "v$VER" "$TAR" "$SUM" --repo "$REPO" --title "v$VER" --notes "$NOTES" --verify-tag
fi
if [ $PRE = 1 ]; then
  echo "release: v$VER published as a prerelease: her Mac will NOT install it"
else
  echo "release: v$VER published: her Mac installs it within ~3 h of being awake, at a quiet moment"
fi
