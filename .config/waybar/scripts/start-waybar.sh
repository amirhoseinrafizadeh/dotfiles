#!/usr/bin/env bash
#
# Start (or restart) waybar for one profile, idempotently.
#
# This script exists because nothing in the shipped sway configuration used to
# launch waybar: there is no `bar { swaybar_command waybar }` block and no
# `exec waybar` line, so on a fresh Fedora or Ubuntu install the bar never
# appeared until it was started by hand. It also fixes the disappearing bar after
# Super+Shift+W: swap.sh ran `pkill -x waybar` and expected `swaymsg reload` to
# bring it back, which it cannot do when no config line starts it.
#
# Usage: start-waybar.sh [profile]      profile = waybar (default) | waybar_1
set -uo pipefail

profile="${1:-waybar}"
case "$profile" in
  waybar | waybar_1) ;;
  *)
    echo "unknown waybar profile: $profile (expected waybar or waybar_1)" >&2
    exit 2
    ;;
esac

config_root="${XDG_CONFIG_HOME:-$HOME/.config}"
profile_dir="$config_root/$profile"

if ! command -v waybar >/dev/null 2>&1; then
  echo "waybar is not installed (apt install waybar / dnf install waybar)" >&2
  exit 0
fi

if [[ ! -f $profile_dir/config ]]; then
  echo "no waybar config at $profile_dir/config" >&2
  exit 1
fi

args=(-c "$profile_dir/config")
[[ -f $profile_dir/style.css ]] && args+=(-s "$profile_dir/style.css")

# One instance only: a reload of the sway config re-runs this script.
pkill -x waybar 2>/dev/null
for _ in 1 2 3 4 5; do
  pgrep -x waybar >/dev/null 2>&1 || break
  sleep 0.2
done
pkill -9 -x waybar 2>/dev/null

log_dir="${XDG_STATE_HOME:-$HOME/.local/state}"
mkdir -p -- "$log_dir"

# Detach so sway's exec does not keep the process group alive, and keep the log
# where it can be inspected after a failed start.
setsid waybar "${args[@]}" >"$log_dir/waybar.log" 2>&1 &
disown
echo "started waybar (${args[*]}) - log: $log_dir/waybar.log"
exit 0
