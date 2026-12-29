#!/usr/bin/env bash
#
# Toggle the waybar profile between the normal look and the "background" look by
# swapping the config/style symlink pairs inside this profile directory.
#
# Bound to Super+Shift+W in sway/config.d/default-options-and-keymaps.conf.
#
# Fixed from the original: it hard-coded ~/.config/waybar (so the copy inside
# waybar_1 swapped the *other* profile's files) and used `pkill -x waybar &&
# swaymsg reload`, which silently did nothing when waybar was not running.
set -uo pipefail

# Operate on the *linked* profile directory under $HOME, never on the repo
# checkout: this script reaches us through a Stow symlink, and moving files
# inside the checkout would rewrite the repository itself. The profile name comes
# from the path the script was called through, so one file serves both
# ~/.config/waybar and ~/.config/waybar_1.
profile="$(basename -- "$(dirname -- "$(dirname -- "${BASH_SOURCE[0]}")")")"
case $profile in
  waybar | waybar_1) ;;
  *) profile=waybar ;;
esac
PROFILE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/$profile"

config_file="$PROFILE_DIR/config"
config_background_file="$PROFILE_DIR/config-background"
style_file="$PROFILE_DIR/style.css"
style_background_file="$PROFILE_DIR/style-background.css"

for f in "$config_file" "$config_background_file" "$style_file" "$style_background_file"; do
  if [[ ! -e $f && ! -L $f ]]; then
    echo "missing $f - nothing to swap" >&2
    exit 1
  fi
done

swap_pair() { # <a> <b>
  local a=$1 b=$2 tmp
  tmp="$(mktemp "${a}.XXXXXX")" || return 1
  rm -f -- "$tmp"
  mv -- "$a" "$tmp"
  mv -- "$b" "$a"
  mv -- "$tmp" "$b"
}

swap_pair "$config_file" "$config_background_file"
swap_pair "$style_file" "$style_background_file"

echo "Swapped the waybar profile in $(basename -- "$PROFILE_DIR")"

# Restart waybar: pkill exits non-zero when it is not running, so do not chain it.
pkill -x waybar 2>/dev/null
sleep 0.3
if command -v swaymsg >/dev/null 2>&1; then
  swaymsg reload
else
  nohup waybar >/dev/null 2>&1 &
  disown
fi
exit 0
