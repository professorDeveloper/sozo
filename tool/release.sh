#!/usr/bin/env bash
# One place to start a release from. It asks which edition, or takes it:
#
#   tool/release.sh                       asks
#   tool/release.sh full patch            every platform, built by GitHub (release.yml)
#   tool/release.sh store ios             the App Store ipa      -> build/store/
#   tool/release.sh store android         the Google Play aab    -> build/store/
#   tool/release.sh store both
#
# full:  the last word is patch, minor, major or none. The release is left as a
#        draft; publishing it on GitHub is what offers it to people.
# store: nothing is uploaded. What the builds need (ids, pages, keys) is read
#        from tool/store/store.env, see store.env.example. Words after the
#        platform go to the build script, e.g. --build-number 12 or --dry-run.
set -euo pipefail

usage() { sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; }
fail() { echo "error: $*" >&2; exit 1; }

here=$(cd "$(dirname "$0")" && pwd)
root=$(git -C "$here" rev-parse --show-toplevel)

# ask "question" answer... : a numbered list, and the choice in $picked.
ask() {
  [[ -t 0 ]] || { usage >&2; fail "say which one: there is nobody to ask here"; }
  local question=$1
  shift
  echo "$question"
  PS3="> "
  select picked in "$@"; do
    [[ -z $picked ]] || break
  done
  [[ -n ${picked:-} ]] || fail "nothing was chosen"
  picked=${picked%% *}
}

mode=${1:-}
case $mode in
  -h | --help) usage; exit 0 ;;
  "") ask "Which edition?" \
    "full   every source; the website, GitHub and Telegram" \
    "store  lawful sources only; the App Store and Google Play"
    mode=$picked ;;
  *) shift ;;
esac

case $mode in
  full)
    bump=${1:-}
    [[ -n $bump ]] || { ask "Which part of the version goes up? Now $(sed -n 's/^version: *//p' "$root/pubspec.yaml")" patch minor major none; bump=$picked; }
    [[ $bump =~ ^(patch|minor|major|none)$ ]] || fail "'$bump' is not patch, minor, major or none"
    command -v gh >/dev/null || fail "this needs GitHub's gh: brew install gh, then gh auth login"
    echo "GitHub will build every platform from master and leave a draft release."
    if [[ -t 0 ]]; then
      read -r -p "Start it? [y/N] " yes
      [[ $yes == [yY]* ]] || fail "not started"
    fi
    cd "$root"
    gh workflow run release.yml --ref master -f bump="$bump" -f release=draft
    echo "Started. Follow it with: gh run watch"
    ;;
  store)
    where=${1:-}
    if [[ -n $where ]]; then shift; else ask "For which store?" ios android both; where=$picked; fi
    [[ $where =~ ^(ios|android|both)$ ]] || fail "'$where' is not ios, android or both"
    if [[ -f $here/store/store.env ]]; then
      set -a
      # shellcheck source=tool/store/store.env.example
      source "$here/store/store.env"
      set +a
    fi
    # One after the other: each of them fills the computer.
    [[ $where == android ]] || "$here/build_store_ios.sh" "$@"
    [[ $where == ios ]] || "$here/build_store_android.sh" "$@"
    ;;
  *) usage >&2; fail "'$mode' is not full or store" ;;
esac
