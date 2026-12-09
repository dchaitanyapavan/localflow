#!/bin/sh
# Remove LocalFlow and everything it stored on this Mac.
#
#     curl -fsSL https://raw.githubusercontent.com/dchaitanyapavan/localflow/main/uninstall.sh | sh
#
# Asks first. Removes the login item and the permissions, then moves the app, its models, settings, history and caches
# to the Trash, so you can still get them back until you empty it.
set -eu

ID=io.github.dchaitanyapavan.localflow
SUPPORT="$HOME/Library/Application Support/LocalFlow"
say() { printf '%s\n' "$*"; }

APPS=""
for dir in /Applications "$HOME/Applications"; do [ -d "$dir/LocalFlow.app" ] && APPS="$APPS$dir/LocalFlow.app
"; done
SIZE=$(du -sh "$SUPPORT" 2>/dev/null | cut -f1 | tr -d ' ')

say "This removes LocalFlow from this Mac:"
[ -n "$APPS" ] && printf '%s' "$APPS" | sed 's/^/  the app: /'
[ -n "$SIZE" ] && say "  models and history: $SUPPORT ($SIZE)"
say "  its settings, caches, login item and permissions"
say "Everything goes to the Trash."
printf 'Continue? [y/N] '
# Read from the keyboard even when this script arrives through a pipe.
answer=""
{ read -r answer < /dev/tty; } 2>/dev/null || true
case "$answer" in y | Y | yes | YES) ;; *) say "Nothing was changed."; exit 0 ;; esac

trash() {
  [ -e "$1" ] || return 0
  name=$(basename "$1")
  target="$HOME/.Trash/$name"
  [ -e "$target" ] && target="$HOME/.Trash/$name $(date +%H.%M.%S)"
  mv "$1" "$target" && say "Moved to the Trash: $1"
}

printf '%s' "$APPS" | while IFS= read -r app; do
  [ -n "$app" ] || continue
  pkill -TERM -f "$app/Contents/MacOS/LocalFlow" 2>/dev/null || true
  n=0
  while pgrep -qf "$app/Contents/MacOS/LocalFlow" && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
  # Only the app can remove its own login item.
  "$app/Contents/MacOS/LocalFlow" --remove-login-item >/dev/null 2>&1 || true
done

tccutil reset All "$ID" >/dev/null 2>&1 || true
defaults delete "$ID" >/dev/null 2>&1 || true

printf '%s' "$APPS" | while IFS= read -r app; do [ -n "$app" ] && trash "$app"; done
trash "$SUPPORT"
trash "$HOME/Library/Caches/$ID"
trash "$HOME/Library/HTTPStorages/$ID"
trash "$HOME/Library/Saved Application State/$ID.savedState"
trash "$HOME/Library/Preferences/$ID.plist"
say "LocalFlow is removed. Empty the Trash to free the space."
