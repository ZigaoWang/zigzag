#!/bin/zsh
# Builds a signed, notarized Zigzag release and its Sparkle appcast.
#
# One-time setup:
#   xcrun notarytool store-credentials zigzag-notary --apple-id <you> --team-id 432GL3WKY2
#   (Sparkle's EdDSA private key lives in the login keychain; see generate_keys.)
#
# Usage: scripts/release.sh            build, sign, notarize, staple
#        scripts/release.sh --publish  also upload the build and appcast to zigzagbrowser.com
#        scripts/release.sh --local    build and sign with Developer ID only, to use on this Mac
#        scripts/release.sh --beta N   build version-beta.N, publish it to the beta feed only (Settings ›
#                                      General › Beta updates), tag the commit vX.Y.Z-beta.N and make it a
#                                      GitHub pre-release; no DMG, website or Homebrew
# Before releasing: add the version's section to CHANGELOG.md (New and Fixed); every place notes appear reads it.
# Translate it into every shipped language's docs/i18n/changelog/CHANGELOG.<language>.md, and every string too:
# scripts/check-strings.py lists what's left. See docs/i18n/README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE=${NOTARY_PROFILE:-zigzag-notary}
SERVER=${SITE_SERVER:-bwh}
SITE_HOST=zigzagbrowser.com
SITE_ROOT=/www/wwwroot/zigzagbrowser.com
OUT=build/release
# Tidier build output when xcbeautify is installed; otherwise just the lines that matter.
pretty() { if command -v xcbeautify >/dev/null; then xcbeautify; else grep -E "error:|ARCHIVE|EXPORT|BUILD" || true; fi; }
rm -rf "$OUT" && mkdir -p "$OUT/updates"
# Scratch files of this run's own, never a fixed name in /tmp another user or process could have made first.
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# Everything is signed by this team alone (scripts/ExportOptions.plist): its Developer ID, never another one that
# happens to be in the keychain.
TEAM=$(/usr/libexec/PlistBuddy -c "Print :teamID" scripts/ExportOptions.plist)
[[ "$TEAM" =~ '^[A-Z0-9]{10}$' ]] || { echo "scripts/ExportOptions.plist has no teamID"; exit 1; }

# The notes come first: CHANGELOG.md needs a section for the version being released, or nothing is built.
PLANNED=$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' project.yml)
grep -q "^## \[$PLANNED\]" CHANGELOG.md || { echo "CHANGELOG.md has no section for $PLANNED. Add one, then release."; exit 1; }

# Every language Zigzag ships has every string translated and reviewed, and this version's notes with the English
# points and issues, or nothing is built. See docs/i18n/README.md.
python3 scripts/check-strings.py --notes "$PLANNED" || { echo "Some strings or notes above aren't translated or still need review. Finish them, then release."; exit 1; }

# The ad blocking scriptlets a release accepts are pinned by hash in the app: one older than Ghostery's newest keeps
# working, but misses its fixes. Pinning is a code change, so it's for before the release, not here.
scripts/pin-scriptlets.sh --check || echo "Warning: the pinned scriptlets aren't the newest. Run scripts/pin-scriptlets.sh, commit, then release."

# Ad blocking's lists reach people only with a release, so old ones miss new ads and the lists' own fixes for sites.
scripts/update_blocklists.sh --check || echo "Warning: the ad blocking lists are over two weeks old. Run scripts/update_blocklists.sh, commit, then release."

# The network to the site and to Apple can drop for a moment: each upload is tried a few times before giving up.
again() { local n; for n in 1 2 3 4 5; do "$@" && return 0; echo "Retrying ($n): $1"; sleep 5; done; return 1; }

# A beta is the planned version with a suffix (0.5.0-beta.2), and its notes are the planned version's.
VERSION_OVERRIDE=()
if [[ "${1:-}" == "--beta" ]]; then
  [[ "${2:-}" == <-> ]] || { echo "Usage: scripts/release.sh --beta N"; exit 1; }
  VERSION_OVERRIDE=(MARKETING_VERSION="$PLANNED-beta.$2")
  # What's New in the app starts with the points since the previous beta. The app can't read git tags, so they're
  # worked out here and built in (project.yml, Beta Notes). No file for a first beta or when nothing is new.
  BETA_NOTES="$PWD/$OUT/BetaNotes.json"
  python3 scripts/release-notes.py --app "$PLANNED-beta.$2" "$PLANNED" "$BETA_NOTES"
  if [[ -f "$BETA_NOTES" ]]; then VERSION_OVERRIDE+=(ZIGZAG_BETA_NOTES="$BETA_NOTES"); fi
fi

# Only --publish and --beta write a feed; a plain or --local run builds without the network or Sparkle's tools.
PUBLISHING=false
if [[ "${1:-}" == "--publish" || "${1:-}" == "--beta" ]]; then PUBLISHING=true; fi

# Sparkle compares build numbers, so a build at or under one already on either feed is never offered to Macs past it:
# 0.10.2 as 183 hid 1.0.0-beta.3 as 182 from anyone switching to betas.
if $PUBLISHING; then
  BUILD=$(awk -F'"' '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' project.yml)
  for feed in appcast beta; do
    xml=$(curl -fsSL --retry 6 --retry-all-errors --retry-delay 5 --max-time 30 "https://$SITE_HOST/updates/$feed.xml") \
      || { echo "Couldn't read the $feed feed to check build numbers."; exit 1; }
    top=$(print -r -- "$xml" | grep -oE '<sparkle:version>[0-9]+' | grep -oE '[0-9]+' | sort -n | tail -1 || true)
    if [[ -n "$top" ]] && (( BUILD <= top )); then
      echo "Build $BUILD isn't above $top, already on the $feed feed. Raise CURRENT_PROJECT_VERSION, then release."
      exit 1
    fi
  done
fi

# A new iCloud record type needs the CloudKit schema deployed to Production first, or released Macs can't save it
# (#646). Betas count too: they use the production database. Compared with the last stable tag, so a beta that
# shipped without the deploy doesn't hide it from the next one.
if $PUBLISHING; then
  LAST_STABLE=$(git tag -l 'v[0-9]*' --sort=-v:refname | grep -v -- - | head -1 || true)
  [[ -n "$LAST_STABLE" ]] || { echo "No stable release tag found to compare iCloud record types with."; exit 1; }
  if ! TYPES_DIFF=$(diff <(zsh scripts/record-types.sh "$LAST_STABLE") <(zsh scripts/record-types.sh)); then
    if [[ "${CLOUDKIT_SCHEMA_DEPLOYED:-}" == 1 ]]; then
      echo "iCloud record types changed since $LAST_STABLE; CLOUDKIT_SCHEMA_DEPLOYED=1 says Production has them."
    else
      echo "iCloud record types changed since $LAST_STABLE (< there, > now):"
      print -r -- "$TYPES_DIFF"
      echo "Deploy the CloudKit schema to Production (CloudKit Console › Schema › Deploy Schema Changes), then run"
      echo "again with CLOUDKIT_SCHEMA_DEPLOYED=1."
      exit 1
    fi
  fi
fi

# Sparkle orders updates by build number: one no higher than what either feed already offers would never arrive.
BUILD=$(awk -F'"' '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' project.yml)
if $PUBLISHING; then
  for FEED in appcast beta; do
    # Only a missing feed (404) means "nothing live yet": any other failure stops here, rather than publishing a
    # build number that may be no higher than the live one.
    STATUS=$(curl -sS --retry 6 --retry-all-errors --retry-delay 5 --max-time 30 -o "$WORK/live-$FEED.xml" -w '%{http_code}' "https://$SITE_HOST/updates/$FEED.xml" || echo 000)
    if [[ "$STATUS" != 200 && "$STATUS" != 404 ]]; then
      echo "Couldn't read the live $FEED feed (HTTP $STATUS), so the build number can't be checked. Try again."
      exit 1
    fi
    LIVE=""
    [[ "$STATUS" == 200 ]] && LIVE=$(grep -oE 'sparkle:version="?>?[0-9]+' "$WORK/live-$FEED.xml" | grep -oE '[0-9]+$' | sort -n | tail -1 || true)
    if [[ -n "$LIVE" && "$BUILD" -le "$LIVE" ]]; then
      echo "CURRENT_PROJECT_VERSION is $BUILD but the $FEED feed already has build $LIVE. Raise it in project.yml, then release."
      exit 1
    fi
  done
fi

scripts/generate.sh -q
# Signing asks Apple's timestamp server for every file it signs, and that server drops a request now and then
# ("The timestamp service is not available"): one drop fails the step, so archiving and exporting get a few tries.
TRIES=4
for try in $(seq 1 $TRIES); do
  rm -rf "$OUT/Zigzag.xcarchive"
  xcodebuild -project Zigzag.xcodeproj -scheme Zigzag -configuration Release -allowProvisioningUpdates \
    -derivedDataPath build/rd -archivePath "$OUT/Zigzag.xcarchive" archive "${VERSION_OVERRIDE[@]}" | pretty || true
  [[ -d "$OUT/Zigzag.xcarchive" ]] && break
  (( try < TRIES )) && { echo "Archive failed, trying again ($try of $TRIES)…"; sleep 20; }
done
[[ -d "$OUT/Zigzag.xcarchive" ]] || { echo "Archive failed"; exit 1; }

# Exporting signs with Developer ID and its provisioning profile (which carries the Keychain access group).
APP="$OUT/export/Zigzag.app"
for try in $(seq 1 $TRIES); do
  rm -rf "$OUT/export"
  xcodebuild -exportArchive -archivePath "$OUT/Zigzag.xcarchive" -exportPath "$OUT/export" \
    -exportOptionsPlist scripts/ExportOptions.plist -allowProvisioningUpdates | pretty || true
  [[ -d "$APP" ]] && break
  (( try < TRIES )) && { echo "Export failed, trying again ($try of $TRIES)…"; sleep 20; }
done
[[ -d "$APP" ]] || { echo "Export failed"; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
if [[ -f "$OUT/BetaNotes.json" ]]; then
  cmp -s "$OUT/BetaNotes.json" "$APP/Contents/Resources/BetaNotes.json" || { echo "The app doesn't have this beta's new points for What's New"; exit 1; }
fi

echo "Verifying signature…"
codesign --verify --deep --strict --verbose=2 "$APP"
APP_SIGNATURE=$(codesign -dvv "$APP" 2>&1 || true)
print -r -- "$APP_SIGNATURE" | grep -E "Authority=Developer ID|TeamIdentifier" || true
[[ "$APP_SIGNATURE" == *"TeamIdentifier=$TEAM"* ]] || { echo "Zigzag isn't signed by team $TEAM"; exit 1; }
# Sync with iCloud: the production database and pushes, allowed by the Developer ID profile inside the app. A
# restricted entitlement the profile doesn't allow would stop Zigzag from opening at all.
print -r -- "$(codesign -d --entitlements - --xml "$APP" 2>/dev/null || true)" > "$WORK/app-entitlements.plist"
ICLOUD_ENV=$(/usr/libexec/PlistBuddy -c "Print :com.apple.developer.icloud-container-environment" "$WORK/app-entitlements.plist" 2>/dev/null || true)
APS_ENV=$(/usr/libexec/PlistBuddy -c "Print :com.apple.developer.aps-environment" "$WORK/app-entitlements.plist" 2>/dev/null || true)
[[ "$ICLOUD_ENV" == "Production" ]] || { echo "Zigzag's iCloud container environment is '$ICLOUD_ENV', not Production"; exit 1; }
[[ "$APS_ENV" == "production" ]] || { echo "Zigzag's push environment is '$APS_ENV', not production"; exit 1; }
security cms -D -i "$APP/Contents/embedded.provisionprofile" > "$WORK/profile.plist" 2>/dev/null || { echo "Zigzag has no provisioning profile"; exit 1; }
PROFILE_CONTAINERS=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.developer.icloud-container-identifiers" "$WORK/profile.plist" 2>/dev/null || true)
[[ "$PROFILE_CONTAINERS" == *"iCloud.wang.zigao.zigzag"* ]] || { echo "Zigzag's provisioning profile doesn't allow its iCloud container"; exit 1; }
# The helpers read what websites send (the picture helper their pictures, the PDF helper their PDFs): each must be
# signed like the app, with the hardened runtime, and sandboxed. Exporting signs them with the app; a release where
# one isn't stops here.
for HELPER_LABEL HELPER_BUNDLE in "picture helper" ZigzagImageDecoder "PDF helper" ZigzagPDFRenderer; do
  HELPER="$APP/Contents/XPCServices/$HELPER_BUNDLE.xpc"
  [[ -d "$HELPER" ]] || { echo "The $HELPER_LABEL is missing"; exit 1; }
  # Read codesign's answers first: with pipefail, grep -q quitting early fails codesign's write and the whole check.
  HELPER_SIGNATURE=$(codesign -dvv "$HELPER" 2>&1 || true)
  HELPER_ENTITLEMENTS=$(codesign -d --entitlements - --xml "$HELPER" 2>/dev/null || true)
  [[ "$HELPER_SIGNATURE" == *"Authority=Developer ID Application"* ]] || { echo "The $HELPER_LABEL isn't signed with Developer ID"; exit 1; }
  [[ "$HELPER_SIGNATURE" == *"TeamIdentifier=$TEAM"* ]] || { echo "The $HELPER_LABEL isn't signed by team $TEAM"; exit 1; }
  [[ "$HELPER_SIGNATURE" =~ "flags=[^ ]*runtime" ]] || { echo "The $HELPER_LABEL lacks the hardened runtime"; exit 1; }
  # Exactly the sandbox, on, and nothing else: not merely the word somewhere (it could be false, or have company).
  print -r -- "$HELPER_ENTITLEMENTS" > "$WORK/entitlements.plist"
  HELPER_GRANTS=$(/usr/libexec/PlistBuddy -c Print "$WORK/entitlements.plist" 2>/dev/null || true)
  [[ "$HELPER_GRANTS" == $'Dict {\n    com.apple.security.app-sandbox = true\n}' ]] || {
    echo "The $HELPER_LABEL's entitlements should be only com.apple.security.app-sandbox = true. They're:"; echo "$HELPER_GRANTS"; exit 1; }
done
# The zigzag command (#214): Zigzag lets it into the AI apps' socket by its signature alone, so it must be signed by the
# team, as the command, with the hardened runtime. A release where it isn't stops here.
CLI="$APP/Contents/Helpers/zigzag"
[[ -x "$CLI" ]] || { echo "The zigzag command is missing"; exit 1; }
CLI_SIGNATURE=$(codesign -dvv "$CLI" 2>&1 || true)
[[ "$CLI_SIGNATURE" == *"Identifier=wang.zigao.zigzag.cli"* ]] || { echo "The zigzag command isn't signed as wang.zigao.zigzag.cli"; exit 1; }
[[ "$CLI_SIGNATURE" == *"Authority=Developer ID Application"* ]] || { echo "The zigzag command isn't signed with Developer ID"; exit 1; }
[[ "$CLI_SIGNATURE" == *"TeamIdentifier=$TEAM"* ]] || { echo "The zigzag command isn't signed by team $TEAM"; exit 1; }
[[ "$CLI_SIGNATURE" =~ "flags=[^ ]*runtime" ]] || { echo "The zigzag command lacks the hardened runtime"; exit 1; }

# The app and each architecture's binary stay within scripts/budgets.json, or nothing is notarized or published.
# Each release's sizes are kept beside the repository, for the change since the last one.
BUDGETS=scripts/budgets.json
SIZES=$(git rev-parse --path-format=absolute --git-common-dir)/zz-release-sizes
mib() { awk -v k="$1" 'BEGIN { printf "%.1f", k / 1024 }'; }
APP_KB=$(du -sk "$APP" | cut -f1)
APP_BUDGET=$(plutil -extract app_mib raw -o - "$BUDGETS")
OVER=()
SIZE_LINE="app $APP_KB"
echo "Size: the app $(mib $APP_KB) MiB (budget $APP_BUDGET MiB)"
(( APP_KB <= APP_BUDGET * 1024 )) || OVER+=("the app")
for ARCH in $(lipo -archs "$APP/Contents/MacOS/Zigzag"); do
  lipo "$APP/Contents/MacOS/Zigzag" -thin "$ARCH" -output "$WORK/Zigzag-$ARCH"
  ARCH_KB=$(( $(stat -f %z "$WORK/Zigzag-$ARCH") / 1024 ))
  ARCH_BUDGET=$(plutil -extract "binary_mib.$ARCH" raw -o - "$BUDGETS" 2>/dev/null) || { echo "$BUDGETS has no budget for $ARCH"; exit 1; }
  echo "Size: the $ARCH binary $(mib $ARCH_KB) MiB (budget $ARCH_BUDGET MiB)"
  (( ARCH_KB <= ARCH_BUDGET * 1024 )) || OVER+=("the $ARCH binary")
  SIZE_LINE+=" $ARCH $ARCH_KB"
done
LAST_SIZES=$(grep -v "^$VERSION " "$SIZES" 2>/dev/null | tail -1 || true)
if [[ -n "$LAST_SIZES" ]]; then
  LAST_KB=$(print -r -- "$LAST_SIZES" | awk '{ for (i = 2; i < NF; i += 2) if ($i == "app") print $(i + 1) }')
  echo "Size: $(awk -v d=$(( APP_KB - LAST_KB )) 'BEGIN { printf "%+.1f", d / 1024 }') MiB since ${LAST_SIZES%% *}"
fi
if (( ${#OVER} )); then
  echo "Over budget: ${(j:, :)OVER}. Make it smaller, or raise $BUDGETS on purpose in its own commit (docs/performance.md)."
  exit 1
fi
{ grep -v "^$VERSION " "$SIZES" 2>/dev/null || true; echo "$VERSION $SIZE_LINE"; } > "$SIZES.$$" && mv "$SIZES.$$" "$SIZES"

if [[ "${1:-}" == "--local" ]]; then
  echo "Done (not notarized): $APP"
  exit 0
fi

ZIP="$OUT/updates/Zigzag-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# Apple's notary service is a long upload from here, and it sometimes times out ("connectTimeout") though nothing is
# wrong with the build. A few tries before giving up; a build Apple rejects still stops at stapling, as before.
# S3 Transfer Acceleration's upload times out from here every time; the plain upload takes seconds.
notarize() {
  for attempt in 1 2 3; do
    xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --no-s3-acceleration --wait && return 0
    [[ $attempt -lt 3 ]] && { echo "Apple's notary service didn't answer; trying again ($((attempt + 1)) of 3)…"; sleep 20; }
  done
  echo "Couldn't reach Apple's notary service after 3 tries. Nothing was published; run the release again later."
  exit 1
}

echo "Notarizing…"
notarize "$ZIP"
xcrun stapler staple "$APP"
rm "$ZIP" && ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
spctl --assess --type execute --verbose "$APP"

# The release notes for the update window: this version's section of CHANGELOG.md as HTML, with each translation's
# in docs/i18n/changelog beside it for a Mac in that language, and for a GitHub release as Markdown
# (build/release/notes.md, for --notes-file). A beta uses the section of the version it leads up to. See scripts/release-notes.py.
write_notes() { python3 scripts/release-notes.py "$VERSION" "$PLANNED" "$OUT"; }
# The notes in each language are files of their own that the feed links to, so they go up before it.
upload_notes() {
  local notes=("$OUT"/updates/Zigzag-"$VERSION".*.html(N))
  if (( ${#notes} )); then again rsync -a "${notes[@]}" "$SERVER:$SITE_ROOT/updates/"; fi
}
# Sparkle's tool comes with the package the archive just resolved.
if $PUBLISHING; then
  GENERATE=$(find build/rd/SourcePackages -name generate_appcast -type f -perm +111 2>/dev/null | head -1 || true)
  [[ -x "$GENERATE" ]] || { echo "Sparkle's generate_appcast wasn't found under build/rd."; exit 1; }
fi

if [[ "${1:-}" == "--beta" ]]; then
  # Only the beta feed: everyone else stays on the stable one. The zip sits with the other releases.
  write_notes
  echo "Writing the beta feed…"
  "$GENERATE" --download-url-prefix "https://$SITE_HOST/releases/" --release-notes-url-prefix "https://$SITE_HOST/updates/" --full-release-notes-url "https://$SITE_HOST/release-notes/" --link "https://$SITE_HOST/" "$OUT/updates"
  mv "$OUT/updates/appcast.xml" "$OUT/updates/beta.xml"
  again rsync -a "$ZIP" "$SERVER:$SITE_ROOT/releases/"
  upload_notes
  again rsync -a "$OUT/updates/beta.xml" "$SERVER:$SITE_ROOT/updates/beta.xml"
  # Every beta is tagged at the commit it was built from (v0.9.1-beta.2), so a report from someone on it can be traced
  # to its exact code.
  if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
    echo "Tag v$VERSION already exists; left as it is."
  else
    git tag -a "v$VERSION" -m "Zigzag $VERSION" HEAD
    again git push -q origin "v$VERSION"
    echo "Tagged v$VERSION."
  fi
  # And gets a GitHub release marked as a pre-release, with its notes and the zip (#251). GitHub never makes a
  # pre-release Latest, and the site's Download and Homebrew go by the stable feed, so they keep serving stable.
  if gh release view "v$VERSION" >/dev/null 2>&1; then
    echo "GitHub release v$VERSION already exists; left as it is."
  else
    # GitHub refuses notes over 125,000 characters.
    python3 scripts/fit-notes.py "$OUT/notes.md" "https://github.com/ZigaoWang/zigzag/blob/v$VERSION/CHANGELOG.md" > "$OUT/github-notes.md"
    again gh release create "v$VERSION" "$ZIP" --verify-tag --prerelease --title "Zigzag $VERSION" --notes-file "$OUT/github-notes.md"
    echo "Published the GitHub pre-release v$VERSION."
  fi
  echo "Done: $VERSION is on the beta feed."
  exit 0
fi

# The DMG people download: the app beside an Applications shortcut, signed, notarized and stapled itself, so it
# opens without a warning on a Mac that has never seen Zigzag. (Updates use the zip above.)
# The window it opens to: Zigzag on the left, Applications on the right, an arrow between, a welcome above, on the
# site's sky (scripts/dmg/background.html, drawn by scripts/dmg/render.swift).
# 432 tall: the 400 the background is drawn for plus the 32-point title bar; Finder shows no tab or status bar there.
DMG="$OUT/Zigzag-$VERSION.dmg"
STAGE=$(mktemp -d)
ditto "$APP" "$STAGE/Zigzag.app"
SetFile -a E "$STAGE/Zigzag.app"
rm -f "$DMG"
create-dmg --volname "Zigzag" --volicon "$APP/Contents/Resources/AppIcon.icns" \
  --background scripts/dmg-background.tiff --window-pos 200 160 --window-size 640 432 --text-size 13 \
  --icon-size 112 --icon "Zigzag.app" 180 200 --hide-extension "Zigzag.app" --app-drop-link 460 200 \
  --no-internet-enable --format UDZO "$DMG" "$STAGE" >/dev/null
rm -rf "$STAGE"
# The identity's own hash, for the team's Developer ID only.
IDENTITY=$(security find-identity -v -p codesigning | awk -v team="($TEAM)\"" 'index($0, "\"Developer ID Application: ") && index($0, team) {print $2; exit}')
[[ -n "$IDENTITY" ]] || { echo "No Developer ID Application identity for team $TEAM in the keychain"; exit 1; }
codesign --sign "$IDENTITY" --timestamp "$DMG"
echo "Notarizing the DMG…"
notarize "$DMG"
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

if [[ "${1:-}" == "--publish" ]]; then
  # The appcast needs Sparkle's signing key from the keychain, which may ask; only publishing needs it.
  # Builds and the feed are served from zigzagbrowser.com (reachable everywhere, no GitHub needed).
  write_notes
  echo "Writing appcast…"
  # Stable rolls out in 7 groups, one more a day, over about a week (docs/releasing.md); betas go to everyone at once.
  "$GENERATE" --phased-rollout-interval 86400 --download-url-prefix "https://$SITE_HOST/releases/" --release-notes-url-prefix "https://$SITE_HOST/updates/" --full-release-notes-url "https://$SITE_HOST/release-notes/" --link "https://$SITE_HOST/" "$OUT/updates"
  echo "Uploading to $SITE_HOST…"
  again rsync -a "$ZIP" "$DMG" "$SERVER:$SITE_ROOT/releases/"
  again ssh "$SERVER" "ln -sfn Zigzag-$VERSION.dmg $SITE_ROOT/releases/Zigzag-latest.dmg && ln -sfn Zigzag-$VERSION.zip $SITE_ROOT/releases/Zigzag-latest.zip"
  upload_notes
  # The feed goes last, so no Mac is offered an update before its zip and notes are there.
  again rsync -a "$OUT/updates/appcast.xml" "$SERVER:$SITE_ROOT/updates/appcast.xml"
  # The beta feed carries each stable release too, so anyone on a beta moves on to it, unless its betas already
  # lead up to a later version (0.5.0-beta.3 leads up to 0.5.0): replacing it then would move them back.
  if BETA_FEED=$(curl -fsSL --retry 6 --retry-all-errors --retry-delay 5 --max-time 30 "https://$SITE_HOST/updates/beta.xml"); then
    NEWEST_BETA=$(print -r -- "$BETA_FEED" | grep -oE '[0-9]+(\.[0-9]+)*-beta\.[0-9]+' | sed -E 's/-beta\.[0-9]+$//' \
      | sort -t. -k1,1n -k2,2n -k3,3n | tail -1 || true)
    if [[ -z "$NEWEST_BETA" ]] || zsh scripts/version-at-least.sh "$VERSION" "$NEWEST_BETA"; then
      again rsync -a "$OUT/updates/appcast.xml" "$SERVER:$SITE_ROOT/updates/beta.xml"
    else
      echo "The beta feed is left as it is: its betas lead up to $NEWEST_BETA, after $VERSION."
    fi
  else
    echo "The beta feed is left as it is: it couldn't be read to check its betas against $VERSION."
  fi
  # The website's changelog page, with this version on top.
  # deploy.sh holds the server's details, so it's kept out of git: a clean checkout (a release worktree) uses the one
  # in the main checkout, with this checkout's site files.
  DEPLOY=site/deploy.sh
  [[ -f "$DEPLOY" ]] || DEPLOY="$(git rev-parse --path-format=absolute --git-common-dir)/../site/deploy.sh"
  if [[ -f "$DEPLOY" ]]; then
    [[ "$DEPLOY" == site/deploy.sh ]] || cp "$DEPLOY" site/deploy.sh
    zsh site/deploy.sh
  else
    echo "No site/deploy.sh found: the website wasn't updated."
  fi
  # The Homebrew cask, in a checkout of ZigaoWang/homebrew-tap beside this repository. It points at the DMG on
  # GitHub Releases, so push the tap only after `gh release create`.
  TAP="${ZIGZAG_TAP:-../homebrew-tap}"
  if [[ -f "$TAP/Casks/zigzag.rb" ]]; then
    SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
    sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$TAP/Casks/zigzag.rb"
    git -C "$TAP" commit -q -am "zigzag $VERSION"
    echo "Homebrew cask bumped to $VERSION in $TAP; push it after the GitHub release is up."
  fi
  # Its betas and older ones are done with: their GitHub pages go, their tags stay.
  zsh scripts/prune-betas.sh "$VERSION" || echo "Old beta release pages weren't removed; run scripts/prune-betas.sh $VERSION."
fi
echo "Done: $ZIP and $DMG"
