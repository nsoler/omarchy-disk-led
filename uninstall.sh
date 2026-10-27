#!/bin/bash
# Removes the Disk LED widget from the Omarchy bar and deletes its files.

set -euo pipefail

ID="nsoler.disk-led"
TARGET="$HOME/.config/omarchy/plugins/$ID"

fail() {
  echo "uninstall.sh: $*" >&2
  exit 1
}

command -v omarchy >/dev/null || fail "omarchy not found; this needs Omarchy 4"

if [[ -d $TARGET/.git ]]; then
  # Installed with --git: Omarchy deletes its own checkout.
  omarchy plugin remove "$ID" --yes
elif [[ -d $TARGET ]]; then
  # Installed by hand: `omarchy plugin remove` would keep a timestamped backup
  # of a non-git folder, so disable it and delete the files ourselves.
  omarchy plugin disable "$ID" >/dev/null 2>&1 || true
  rm -rf -- "$TARGET"
  omarchy-shell shell rescanPlugins >/dev/null
else
  echo "Disk LED is not installed."
  exit 0
fi

echo "Disk LED removed."
