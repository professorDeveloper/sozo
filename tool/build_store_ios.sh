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
#   --dry-run   print the commands and files, run nothing
#   --prepare   make and check the build copy, then stop before building
#
# The build runs on a temporary copy of the committed HEAD, so this checkout is
# never edited and there is nothing to restore if the build fails.
set -euo pipefail

usage() { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; }
fail() { echo "error: $*" >&2; exit 1; }

team=${SOZO_TEAM_ID:-}
bundle=${SOZO_BUNDLE_ID:-}
terms=${SOZO_TERMS_URL:-}
privacy=${SOZO_PRIVACY_URL:-}
dry=0
prepare=0

while (($#)); do
  case $1 in
    --team) team=${2:-}; shift 2 || fail "--team needs a value" ;;
    --bundle-id) bundle=${2:-}; shift 2 || fail "--bundle-id needs a value" ;;
    --terms-url) terms=${2:-}; shift 2 || fail "--terms-url needs a value" ;;
    --privacy-url) privacy=${2:-}; shift 2 || fail "--privacy-url needs a value" ;;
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
for url in "$terms" "$privacy"; do
  [[ -z $url || $url =~ ^https://[A-Za-z0-9./_-]+$ ]] || fail "'$url' is not an https address"
done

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

quoted() {
  if [[ $1 =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then
    printf ' %s' "$1"
  else
    printf " '%s'" "${1//\'/\'\\\'\'}"
  fi
}

run() {
  local word
  printf '+'
  for word in "$@"; do quoted "$word"; done
  printf '\n'
  ((dry)) || "$@"
}

write() {
  local path=$1 text
  text=$(cat)
  printf '+ write %s\n%s\n' "$path" "$(sed 's/^/    /' <<<"$text")"
  ((dry)) || printf '%s\n' "$text" >"$path"
}

if [[ -n $(git -C "$root" status --porcelain --untracked-files=no) ]]; then
  echo "note: uncommitted changes are not part of this build, only HEAD is" >&2
fi
# Without them the app would open the public legal pages, which link to the
# other Sozo downloads.
if [[ -z $terms || -z $privacy ]] && ((!dry && !prepare)); then
  fail "--terms-url and --privacy-url are required: the pages of this edition"
fi

# --- The copy -----------------------------------------------------------------

run git -C "$root" archive --format=tar --output="$work/src.tar" HEAD
run mkdir -p "$src"
run tar -xf "$work/src.tar" -C "$src"
# Declared as an asset, so it ships readable inside the app. This edition needs
# none of its keys: analytics stays off without one, and the privacy answers
# given to Apple say so.
run touch "$src/.env"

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

# Extension runtimes, their site patches, the TV channel logos, and posters this
# edition has no right to show: it has its own in assets/posters.
for asset in assets/js/ assets/lnreader/patches/ assets/onboarding/ assets/onboarding/channels/; do
  run sed -i '' "\\#^ *- $asset\$#d" "$src/pubspec.yaml"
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
  ! grep -Eq 'assets/(js|lnreader|onboarding)' "$src/pubspec.yaml" || fail "an extension asset is still in pubspec.yaml"
  ! grep -rq 'QR' "$plist" "$src"/ios/Runner/*.lproj/InfoPlist.strings || fail "a permission text still mentions the TV QR code"
  [[ ! -s $src/.env ]] || fail "the .env copy is not empty"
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
run flutter pub get --enforce-lockfile
defines=(--dart-define=SOZO_STORE=true)
[[ -z $terms ]] || defines+=(--dart-define=SOZO_TERMS_URL="$terms")
[[ -z $privacy ]] || defines+=(--dart-define=SOZO_PRIVACY_URL="$privacy")
run env XCODE_XCCONFIG_FILE="$work/store.xcconfig" \
  flutter build ipa --release "${defines[@]}" \
  --export-options-plist="$work/ExportOptions.plist"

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
fi

run rm -rf "$out"
run mkdir -p "$out"
run cp -R "$archive" "$out/"
if ((dry)); then
  echo "+ cp $src/build/ios/ipa/*.ipa $out/"
else
  cp "$src"/build/ios/ipa/*.ipa "$out/"
fi
if ((dry)); then
  echo "Dry run: nothing was built and nothing was changed."
else
  echo "Built, not uploaded: $out"
fi
