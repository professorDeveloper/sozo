# Shared by build_store_ios.sh and build_store_android.sh. They set $root (this
# checkout), $work (an empty temporary folder), $src ($work/src) and $dry first.

fail() { echo "error: $*" >&2; exit 1; }

quoted() {
  if [[ $1 =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then
    printf ' %s' "$1"
  else
    printf " '%s'" "${1//\'/\'\\\'\'}"
  fi
}

# Prints a command, and runs it unless this is a dry run.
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

check_url() {
  [[ -z $1 || $1 =~ ^https://[A-Za-z0-9./_-]+$ ]] || fail "'$1' is not an https address"
}

# Without them the app would open the public legal pages, which link to the
# other Sozo downloads.
need_legal_pages() {
  [[ -n $terms && -n $privacy ]] || fail "--terms-url and --privacy-url are required: the pages of this edition"
}

# A copy of the committed HEAD, so this checkout is never edited and there is
# nothing to restore if the build fails.
copy_head() {
  if [[ -n $(git -C "$root" status --porcelain --untracked-files=no) ]]; then
    echo "note: uncommitted changes are not part of this build, only HEAD is" >&2
  fi
  run git -C "$root" archive --format=tar --output="$work/src.tar" HEAD
  run mkdir -p "$src"
  run tar -xf "$work/src.tar" -C "$src"
  # Declared as an asset, so it ships readable inside the app. This edition needs
  # none of its keys: analytics stays off without one, and the privacy answers
  # given to the stores say so.
  run touch "$src/.env"
}

# Extension runtimes, their site patches, the TV channel logos, and posters this
# edition has no right to show: it has its own in assets/posters.
strip_assets() {
  local asset
  for asset in assets/js/ assets/lnreader/patches/ assets/onboarding/ assets/onboarding/channels/; do
    run sed -i.bak "\\#^ *- $asset\$#d" "$src/pubspec.yaml"
  done
  run rm -f "$src/pubspec.yaml.bak"
  ((dry)) && return
  ! grep -Eq 'assets/(js|lnreader|onboarding)' "$src/pubspec.yaml" || fail "an extension asset is still in pubspec.yaml"
  [[ ! -s $src/.env ]] || fail "the .env copy is not empty"
}

# The switch itself, and the pages of this edition.
store_defines() {
  defines=(--dart-define=SOZO_STORE=true)
  [[ -z $terms ]] || defines+=(--dart-define=SOZO_TERMS_URL="$terms")
  [[ -z $privacy ]] || defines+=(--dart-define=SOZO_PRIVACY_URL="$privacy")
  [[ -z ${number:-} ]] || defines+=(--build-number="$number")
}
