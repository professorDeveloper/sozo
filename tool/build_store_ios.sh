#!/usr/bin/env bash
# Builds the App Store edition of the iOS app and leaves the archive and the
# ipa in build/store/. It never uploads: sending the ipa to Apple is a separate,
# deliberate step for the owner.
#
#   tool/build_store_ios.sh --team ABCDE12345 --bundle-id com.example.app
#
# The team and the bundle id can also come from SOZO_TEAM_ID and SOZO_BUNDLE_ID.
#
#   --terms-url URL, --privacy-url URL
#               the legal pages of this edition (SOZO_TERMS_URL, SOZO_PRIVACY_URL);
#               a build needs both, a dry run or --prepare does not
#   --build-number N
#               in place of the one in pubspec.yaml; Apple takes each number once
#   --no-sign   an archive without a signature and no ipa: tries the release build
#               for a real iPhone and asks the Apple account for nothing
#   --dry-run   print the commands and files, run nothing
#   --prepare   make and check the build copy, then stop before building
#
# The build runs on a temporary copy of the committed HEAD.
set -euo pipefail

usage() { sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; }
# shellcheck source=tool/store/common.sh
source "$(dirname "$0")/store/common.sh"

team=${SOZO_TEAM_ID:-}
bundle=${SOZO_BUNDLE_ID:-}
terms=${SOZO_TERMS_URL:-}
privacy=${SOZO_PRIVACY_URL:-}
dry=0
sign=1
prepare=0
number=

while (($#)); do
  case $1 in
    --team) team=${2:-}; shift 2 || fail "--team needs a value" ;;
    --bundle-id) bundle=${2:-}; shift 2 || fail "--bundle-id needs a value" ;;
    --terms-url) terms=${2:-}; shift 2 || fail "--terms-url needs a value" ;;
    --privacy-url) privacy=${2:-}; shift 2 || fail "--privacy-url needs a value" ;;
    --build-number) number=${2:-}; shift 2 || fail "--build-number needs a value" ;;
    --no-sign) sign=0; shift ;;
    --dry-run) dry=1; shift ;;
    --prepare) prepare=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; fail "unknown argument: $1" ;;
  esac
done

if [[ -z $team || -z $bundle ]]; then
  usage >&2
  fail "the Apple team id and the bundle id are both required"
fi
[[ $team =~ ^[A-Z0-9]{10}$ ]] || fail "'$team' is not an Apple team id (10 letters and digits)"
[[ $bundle =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "'$bundle' is not a bundle id"
check_url "$terms"
check_url "$privacy"
[[ -z $number || $number =~ ^[1-9][0-9]*$ ]] || fail "'$number' is not a build number"

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
out="$root/build/store"

if ((dry)); then
  work="<temporary folder>"
else
  work=$(mktemp -d "${TMPDIR:-/tmp}/sozo-store.XXXXXX")
  trap 'rm -rf "$work"' EXIT
  trap 'exit 130' INT TERM
fi
src="$work/src"
plist="$src/ios/Runner/Info.plist"

((dry || prepare)) || need_legal_pages

copy_head
strip_assets

# --- What this edition does not declare ----------------------------------------

# "Open with Sozo" for extension repository files.
for key in UTImportedTypeDeclarations CFBundleDocumentTypes LSSupportsOpeningDocumentsInPlace; do
  run plutil -remove "$key" "$plist"
done

# The camera only takes a profile picture here, not the TV QR code, and photos
# are only picked, never saved.
for strings in "$root"/ios/Runner/*.lproj/InfoPlist.strings; do
  lang=$(basename "$(dirname "$strings")" .lproj)
  run plutil -convert xml1 "$src/ios/Runner/$lang.lproj/InfoPlist.strings"
done
for pair in NSCameraUsageDescription=camera NSPhotoLibraryUsageDescription=photo; do
  key=${pair%%=*}
  texts="$root/tool/store/${pair#*=}_usage.strings"
  run plutil -replace "$key" -string "$(plutil -extract Base raw "$texts")" "$plist"
  for strings in "$root"/ios/Runner/*.lproj/InfoPlist.strings; do
    lang=$(basename "$(dirname "$strings")" .lproj)
    text=$(plutil -extract "$lang" raw "$texts") || fail "no text for $lang in $texts"
    run plutil -replace "$key" -string "$text" "$src/ios/Runner/$lang.lproj/InfoPlist.strings"
  done
done

# Nothing here saves a picture, but the library that could is in the build, so
# Apple asks for a text. It is never shown.
run plutil -replace NSPhotoLibraryAddUsageDescription \
  -string "A picture is saved to your photos only when you ask for it." "$plist"
for strings in "$root"/ios/Runner/*.lproj/InfoPlist.strings; do
  lang=$(basename "$(dirname "$strings")" .lproj)
  run plutil -remove NSPhotoLibraryAddUsageDescription "$src/ios/Runner/$lang.lproj/InfoPlist.strings"
done

# --- Signing and the compile-time switch ----------------------------------------

# Settings given on the xcodebuild command line, or through FLUTTER_XCODE_*,
# reach every target, and a framework with the app's bundle id is rejected by
# App Store Connect. This names the Runner target only.
write "$work/store.xcconfig" <<EOF
SOZO_BUNDLE_ID_Runner = $bundle
PRODUCT_BUNDLE_IDENTIFIER = \$(SOZO_BUNDLE_ID_\$(TARGET_NAME:c99extidentifier):default=\$(inherited))
DEVELOPMENT_TEAM = $team
SWIFT_ACTIVE_COMPILATION_CONDITIONS = \$(inherited) SOZO_STORE
EOF

# "export" writes the ipa to disk; "upload" would send it to Apple.
write "$work/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>app-store-connect</string>
  <key>destination</key>
  <string>export</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>$team</string>
</dict>
</plist>
EOF

if ((!dry)); then
  for key in UTImportedTypeDeclarations CFBundleDocumentTypes LSSupportsOpeningDocumentsInPlace; do
    ! plutil -extract "$key" raw "$plist" >/dev/null 2>&1 || fail "$key is still in Info.plist"
  done
  ! grep -rq 'QR' "$plist" "$src"/ios/Runner/*.lproj/InfoPlist.strings || fail "a permission text still mentions the TV QR code"
  plutil -lint "$plist" "$work/ExportOptions.plist" "$src"/ios/Runner/*.lproj/InfoPlist.strings >/dev/null
fi
if ((prepare)); then
  echo "The build copy is right. Nothing was built."
  exit 0
fi

# --- Build ----------------------------------------------------------------------

if ((dry)); then
  echo "+ cd $src"
else
  cd "$src"
fi
get_packages
store_defines
if ((sign)); then
  how=(--export-options-plist="$work/ExportOptions.plist")
else
  how=(--no-codesign)
fi
run env XCODE_XCCONFIG_FILE="$work/store.xcconfig" \
  flutter build ipa --release "${defines[@]}" "${how[@]}"

archive="$src/build/ios/archive/Runner.xcarchive"
app="$archive/Products/Applications/Runner.app"

if ((!dry)); then
  got=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
  [[ $got == "$bundle" ]] || fail "the archive has the bundle id $got"
  ! plutil -extract CFBundleDocumentTypes raw "$app/Info.plist" >/dev/null 2>&1 || fail "the archive still opens repository files"
  for strings in "$root"/ios/Runner/*.lproj/InfoPlist.strings; do
    lang=$(basename "$(dirname "$strings")" .lproj)
    [[ -f $app/$lang.lproj/InfoPlist.strings ]] || fail "the archive has no permission texts for $lang"
  done
  ! ls "$app/Frameworks" | grep -iE 'amplitude|mlkit|mlimage|mobile_scanner' || fail "a library this edition leaves out is in the archive"
fi

# The Google Play package is in the same folder: only what this script made goes.
run rm -rf "$out/Runner.xcarchive" "$out"/*.ipa
run mkdir -p "$out"
run cp -R "$archive" "$out/"
if ((!sign)); then
  echo "No signature, so no ipa."
elif ((dry)); then
  echo "+ cp $src/build/ios/ipa/*.ipa $out/"
else
  cp "$src"/build/ios/ipa/*.ipa "$out/"
fi
if ((dry)); then
  echo "Dry run: nothing was built and nothing was changed."
else
  echo "Built, not uploaded: $out"
fi
