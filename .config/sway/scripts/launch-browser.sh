#!/usr/bin/env bash
#
# Start a web browser, preferring whichever install actually exists.
#
# The original configuration hard-coded two different answers in two different
# places: `exec swaymsg "workspace 2; exec brave-browser"` for autostart and
# `exec flatpak run com.brave.Browser` for Super+O. On Ubuntu neither is
# guaranteed - Brave is a third-party package, and the Flatpak is optional - so a
# missing browser silently produced no window (or a sway error).
#
# Order: native Brave -> Flatpak Brave -> Firefox -> Chromium -> google-chrome.
set -uo pipefail

if command -v brave-browser >/dev/null 2>&1; then
  exec brave-browser "$@"
fi

if command -v flatpak >/dev/null 2>&1; then
  installed="$(flatpak list --app --columns=id 2>/dev/null || true)"
  if [[ $installed == *"com.brave.Browser"* ]]; then
    exec flatpak run com.brave.Browser "$@"
  fi
fi

for candidate in firefox firefox-esr chromium chromium-browser google-chrome; do
  if command -v "$candidate" >/dev/null 2>&1; then
    exec "$candidate" "$@"
  fi
done

echo "no browser found: install one with 'apt install brave-browser' / 'dnf install brave-browser'" >&2
echo "or run: ./install.sh --with-brave" >&2
exit 0
