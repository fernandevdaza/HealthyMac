#!/bin/zsh
# Builds the release app and wraps it in target/release/HealthyMac-mac-<arch>.dmg, ready to publish.
#
# With a "Developer ID Application" identity in the keychain the app and the DMG are signed with it,
# notarized by Apple and stapled, so the DMG opens like any other download. Notarization uses the
# notarytool keychain profile named by HEALTHYMAC_NOTARY_PROFILE (default "healthymac"), created once
# with `xcrun notarytool store-credentials healthymac`. Without a Developer ID, everything is signed
# ad hoc: enough for Apple Silicon to run it, but browsers' downloads get blocked by Gatekeeper.
set -eu
root="${0:A:h:h}"
cd "$root"
profile_name="${HEALTHYMAC_NOTARY_PROFILE:-healthymac}"
app="target/release/HealthyMac.app"

# The signing identity, by SHA-1 (see bundle.sh), shared with bundle.sh so both sign the same way.
identity="${HEALTHYMAC_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
  | awk '/"Developer ID Application: / { print $2; exit }')}"
export HEALTHYMAC_SIGN_IDENTITY="${identity:--}"
notarize=false
if [[ -n "$identity" && "$identity" != "-" ]]; then
  # Checked before the build, so a missing profile doesn't cost a full compile.
  if ! xcrun notarytool history --keychain-profile "$profile_name" >/dev/null 2>&1; then
    echo "There is a Developer ID to sign with, but the notarytool profile \"$profile_name\"" >&2
    echo "doesn't work. Create it with: xcrun notarytool store-credentials $profile_name" >&2
    exit 1
  fi
  notarize=true
fi

cargo build --release -p hm-app
scripts/bundle.sh release >/dev/null
codesign --verify --deep --strict "$app"

submit() {
  echo "Notarizing ${1:t}…" >&2
  local log="$stage/notary.log"
  xcrun notarytool submit "$1" --keychain-profile "$profile_name" --wait --timeout 30m | tee "$log" >&2
  local id="$(sed -n 's/^ *id: //p' "$log" | head -1)"
  local outcome="$(sed -n 's/^ *status: //p' "$log" | tail -1)"
  if [[ "$outcome" != "Accepted" ]]; then
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$profile_name" >&2
    echo "Notarization of ${1:t} ended as: ${outcome:-unknown}" >&2
    exit 1
  fi
}

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

if $notarize; then
  # The app is notarized and stapled first, so it opens without a network check once copied out.
  ditto -c -k --keepParent "$app" "$stage/HealthyMac.zip"
  submit "$stage/HealthyMac.zip"
  xcrun stapler staple -q "$app"
  rm "$stage/HealthyMac.zip"
fi

mkdir "$stage/dmg"
ditto "$app" "$stage/dmg/HealthyMac.app"
ln -s /Applications "$stage/dmg/Applications"

dmg="$root/target/release/HealthyMac-mac-$(uname -m).dmg"
hdiutil create -quiet -ov -volname HealthyMac -srcfolder "$stage/dmg" -format UDZO "$dmg"

if $notarize; then
  codesign --force --timestamp --sign "$identity" "$dmg"
  submit "$dmg"
  xcrun stapler staple -q "$dmg"
  spctl --assess --type open --context context:primary-signature "$dmg"
  spctl --assess --type execute "$app"
fi
echo "$dmg"
