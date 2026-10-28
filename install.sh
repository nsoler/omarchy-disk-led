#!/bin/bash
# Installs the Disk LED widget into the Omarchy 4 bar, or moves it if it is
# already there.
#
#   ./install.sh                 ask which section (left, center, right)
#   ./install.sh right           install into the right section
#   ./install.sh left --git URL  install from a git repo with `omarchy plugin add`

set -euo pipefail

ID="nsoler.disk-led"
PLUGINS_DIR="$HOME/.config/omarchy/plugins"
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
FILES=(manifest.json Widget.qml Model.js icon.png)

fail() {
  echo "install.sh: $*" >&2
  exit 1
}

section=""
git_url=""
while (( $# > 0 )); do
  case "$1" in
  left | center | right) section="$1"; shift ;;
  --section) section="${2:-}"; shift 2 ;;
  --git) git_url="${2:-}"; [[ -n $git_url ]] || fail "--git requires a URL"; shift 2 ;;
  -h | --help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) fail "unknown argument: $1 (expected left, center, right, or --git URL)" ;;
  esac
done

command -v omarchy >/dev/null || fail "omarchy not found; this needs Omarchy 4"
command -v jq >/dev/null || fail "jq not found"

if [[ -z $section ]]; then
  if [[ -t 0 ]] && command -v gum >/dev/null; then
    section=$(printf '%s\n' left center right |
      gum choose --header="Place Disk LED in which bar section?" --selected right) || fail "cancelled"
  else
    section="right"
  fi
fi
[[ $section =~ ^(left|center|right)$ ]] || fail "section must be left, center, or right"

plugin_state() {
  omarchy plugin list --json | jq -r --arg id "$ID" \
    'map(select(.id == $id))[0] | if . == null then "missing" elif .enabled then "enabled" else "disabled" end'
}

state=$(plugin_state)

if [[ $state == "missing" ]]; then
  if [[ -n $git_url ]]; then
    omarchy plugin add "$git_url" --yes
  else
    # Install by hand, as the Omarchy shell README describes: plain files in
    # the plugins directory, then a rescan so the shell discovers them.
    target="$PLUGINS_DIR/$ID"
    [[ ! -e $target ]] || fail "$target exists but the shell does not know it; remove it first"
    mkdir -p "$target"
    for f in "${FILES[@]}"; do cp -- "$HERE/$f" "$target/$f"; done
    omarchy plugin validate "$target"
    omarchy-shell shell rescanPlugins >/dev/null
  fi

  for _ in $(seq 40); do
    [[ $(plugin_state) != "missing" ]] && break
    sleep 0.05
  done
  state=$(plugin_state)
  [[ $state != "missing" ]] || fail "the shell did not discover $ID"
fi

if [[ $state == "enabled" ]]; then
  omarchy bar move "$ID" --section "$section"
else
  omarchy plugin enable "$ID" --section "$section"
fi

echo "Disk LED is in the $section section of the bar."
