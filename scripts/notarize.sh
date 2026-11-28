#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
identity=${DEVELOPER_ID_APPLICATION:-}
profile=${NOTARY_PROFILE:-NodeRadar-notary}
case "$identity" in
  "Developer ID Application: "*) ;;
  *) echo 'Set DEVELOPER_ID_APPLICATION to the full name of a Developer ID Application identity.' >&2; exit 2 ;;
esac
if ! /usr/bin/security find-identity -v -p codesigning | /usr/bin/grep -Fq "\"$identity\""; then
  echo 'The selected identity and its private key must be available in the signing keychain.' >&2
  exit 2
fi

./scripts/test.sh
./scripts/build.sh
# Keep the submission separate from the ordinary development archive.
mkdir -p build/notarized
stage=$(mktemp -d "$PWD/build/notarized/run.XXXXXXXX")
app="$stage/NodeRadar.app"
archive="$stage/NodeRadar-macOS-universal.zip"
ditto build/NodeRadar.app "$app"
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$stage/submission.zip"
receipt="$stage/submission.plist"
if ! xcrun notarytool submit "$stage/submission.zip" --keychain-profile "$profile" --wait --output-format plist >"$receipt"; then
  echo "Submission failed. See $receipt and the notarytool diagnostic." >&2
  exit 1
fi
status=$(plutil -extract status raw "$receipt")
if [ "$status" != Accepted ]; then
  id=$(plutil -extract id raw "$receipt")
  xcrun notarytool log "$id" --keychain-profile "$profile" "$stage/notary-log.json"
  echo "Notarization status: $status. See $stage/notary-log.json." >&2
  exit 1
fi
xcrun stapler staple "$app"
xcrun stapler validate "$app"
ditto -c -k --keepParent "$app" "$archive"
mkdir "$stage/check"
ditto -x -k "$archive" "$stage/check"
verified="$stage/check/NodeRadar.app"
codesign --verify --strict "$verified"
xcrun stapler validate "$verified"
spctl --assess --type execute --verbose=2 "$verified"
echo "Verified release archive: $archive"
