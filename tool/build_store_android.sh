#!/usr/bin/env bash
# Builds the Google Play edition of the Android app and leaves the .aab in
# build/store/. It never uploads: sending it to Google is a separate, deliberate
# step for the owner.
#
#   tool/build_store_android.sh --app-id com.example.app --key upload-key.properties
#
# Both can also come from SOZO_PLAY_APP_ID and SOZO_PLAY_KEY.
#
#   --key FILE  the upload key: storeFile, storePassword, keyAlias, keyPassword,
#               one per line; storeFile is looked up next to FILE
#   --apk       an APK to try on a phone instead, signed with the debug key when
#               there is no --key
#   --terms-url URL, --privacy-url URL
#               the legal pages of this edition (SOZO_TERMS_URL, SOZO_PRIVACY_URL);
#               an .aab needs both
#   --build-number N
#               in place of the one in pubspec.yaml; Google takes each number once
#   --dry-run   print the commands and files, run nothing
#
# The build runs on a temporary copy of the committed HEAD.
set -euo pipefail

usage() { sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//'; }
# shellcheck source=tool/store/common.sh
source "$(dirname "$0")/store/common.sh"

app_id=${SOZO_PLAY_APP_ID:-}
key=${SOZO_PLAY_KEY:-}
terms=${SOZO_TERMS_URL:-}
privacy=${SOZO_PRIVACY_URL:-}
dry=0
apk=0
number=

while (($#)); do
  case $1 in
    --app-id) app_id=${2:-}; shift 2 || fail "--app-id needs a value" ;;
    --key) key=${2:-}; shift 2 || fail "--key needs a value" ;;
    --terms-url) terms=${2:-}; shift 2 || fail "--terms-url needs a value" ;;
    --privacy-url) privacy=${2:-}; shift 2 || fail "--privacy-url needs a value" ;;
    --build-number) number=${2:-}; shift 2 || fail "--build-number needs a value" ;;
    --apk) apk=1; shift ;;
    --dry-run) dry=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; fail "unknown argument: $1" ;;
  esac
done

[[ -n $app_id ]] || { usage >&2; fail "the app id is required"; }
[[ $app_id =~ ^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$ ]] || fail "'$app_id' is not an app id"
# The full app's id: one would be installed over the other.
[[ $app_id != com.soplay.sozo ]] || fail "com.soplay.sozo is the full app; this edition needs an id of its own"
check_url "$terms"
check_url "$privacy"
[[ -z $number || $number =~ ^[1-9][0-9]*$ ]] || fail "'$number' is not a build number"
if ((!apk && !dry)); then
  need_legal_pages
  [[ -n $key ]] || fail "--key is required: Google refuses an app signed with the debug key"
fi
[[ -z $key || -f $key ]] || fail "no such file: $key"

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

copy_head
strip_assets

if [[ -n $key ]]; then
  echo "+ sign with $key"
  if ((!dry)); then
    folder=$(cd "$(dirname "$key")" && pwd)
    store=$(sed -n 's/^storeFile=//p' "$key" | tr -d '\r')
    [[ $store == /* ]] || store="$folder/$store"
    [[ -f $store ]] || fail "the key file names a keystore that is not there: $store"
    { grep -v '^storeFile=' "$key"; echo "storeFile=$store"; } >"$src/android/app/upload-key.properties"
    chmod 600 "$src/android/app/upload-key.properties"
  fi
fi

if ((dry)); then
  echo "+ cd $src"
else
  cd "$src"
fi
run flutter pub get --enforce-lockfile
store_defines
if ((apk)); then
  run flutter build apk --release --target-platform android-arm64 "${defines[@]}" -P "sozo.storeAppId=$app_id"
  built=build/app/outputs/flutter-apk/app-release.apk
else
  run flutter build appbundle --release "${defines[@]}" -P "sozo.storeAppId=$app_id"
  built=build/app/outputs/bundle/release/app-release.aab
fi
run python3 "$root/tool/check_store_android.py" "$built" --app-id "$app_id"

run mkdir -p "$out"
run cp "$built" "$out/Sozo-store.${built##*.}"
if ((dry)); then
  echo "Dry run: nothing was built and nothing was changed."
else
  echo "Built, not uploaded: $out/Sozo-store.${built##*.}"
fi
