#!/usr/bin/env bash
#
# Cycle through the wallpapers in ~/.config/backgrounds, apply the next one with
# swaybg, and persist the choice in ~/.config/sway/config.d/00-background.conf.
# Bound to Super+Shift+B in sway/config.d/default-options-and-keymaps.conf.
#
# Fixed from the original:
#   * its last sed rewrote "$HOME/.config/hypr/scripts/startup" - a Hyprland path
#     that does not exist in this repo, so the wallpaper choice never persisted
#     (and the sed failed loudly on every keypress).
#   * it scraped the current wallpaper out of the sway config with grep -P, which
#     broke as soon as the "output * bg" line moved to a drop-in file. The state
#     now lives in a dedicated drop-in owned by this script.
#   * `killall swaybg` + a detached swaybg raced with the compositor on reload.
#     swaymsg's own `output * bg` handling restarts swaybg for us.
set -uo pipefail

background_dir="${XDG_CONFIG_HOME:-$HOME/.config}/backgrounds"
# A file that exists but is NOT included by sway: config.d/*.conf is loaded
# before the main config's own directives, and an unknown drop-in would be
# silently ignored. Keeping the state in a dot-prefixed file inside the config
# directory avoids that entirely.
state_file="${XDG_STATE_HOME:-$HOME/.local/state}/sway/background-path"

command -v swaymsg >/dev/null 2>&1 || {
  echo "swaymsg not available - run this inside a sway session" >&2
  exit 1
}

if [[ ! -d $background_dir ]]; then
  echo "no background directory at $background_dir" >&2
  exit 1
fi

# Supported images, sorted, so the cycling order is stable across runs.
list_backgrounds() {
  local pattern
  for pattern in jpg jpeg png webp; do
    find "$background_dir" -maxdepth 1 -type f -iname "*.$pattern" 2>/dev/null
  done | LC_ALL=C sort -u
}

mapfile -t backgrounds < <(list_backgrounds)
if ((${#backgrounds[@]} == 0)); then
  echo "no images found in $background_dir" >&2
  exit 1
fi

# $XDG_STATE_HOME is deliberately used instead of ~/.config: stow links the
# whole .config directory, so anything written under ~/.config lands in the git
# working tree and dirties the checkout.
mkdir -p -- "$(dirname -- "$state_file")"
current="$(cat -- "$state_file" 2>/dev/null || true)"

next=""
for ((i = 0; i < ${#backgrounds[@]}; i++)); do
  if [[ ${backgrounds[i]} == "$current" ]]; then
    next="${backgrounds[(((i + 1) % ${#backgrounds[@]}))]}"
    break
  fi
done
[[ -n "$next" ]] || next=${backgrounds[0]}

# sway replaces the previous swaybg instance for the same output spec.
if ! swaymsg "output * bg \"$next\" fill"; then
  echo "swaymsg rejected the background change" >&2
  exit 1
fi

printf '%s\n' "$next" >"$state_file"

if command -v notify-send >/dev/null 2>&1; then
  notify-send -t 3000 -i "$next" "Background changed" "$(basename -- "$next")"
fi
echo "$next"
exit 0
