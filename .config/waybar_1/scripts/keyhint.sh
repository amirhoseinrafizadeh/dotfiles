#!/usr/bin/env bash
#
# Keybinding cheat sheet for this Sway configuration.
#
# Rewritten: the previous version was copied from Garuda Sway-WM and listed
# wofi, termite and nwggrid - none of which this config uses (Mod4 + ghostty +
# the rofi scripts under ~/.config/rofi).
set -uo pipefail

title="Sway keybindings (Mod = Super)"

# key | description | command
rows=(
  "Super+Enter|terminal|ghostty"
  "Super+D|application launcher|rofi launcher"
  "Super+P|power menu|lock / logout / suspend / reboot / shutdown"
  "Super+Shift+N|notification history|dunstctl"
  "Super+Shift+P|window switcher|rofi -show window"
  "Super+Shift+V|clipboard history|cliphist + rofi + wl-copy"
  "Super+N|file manager|thunar"
  "Super+O|web browser|brave (apt or flatpak)"
  "Super+1..0|switch to workspace 1-10|swaymsg"
  "Super+Shift+1..0|move window to workspace|swaymsg"
  "Super+H/J/K/L|focus (also arrow keys)|"
  "Super+Shift+H/J/K/L|move window (also arrow keys)|"
  "Super+R|resize mode|then arrows, Esc to leave"
  "Super+B / Super+V|split horizontal / vertical|"
  "Super+S / Super+W / Super+E|stacked / tabbed / toggle split|"
  "Super+F|fullscreen|"
  "Super+Space|toggle focus tiling <-> floating|"
  "Super+Shift+Space|toggle floating|"
  "Super+A|focus parent|"
  "Super+Shift+Minus / Super+Minus|to / from scratchpad|"
  "Super+C|reload sway|"
  "Super+F1|lock screen|swaylock via lockman.sh"
  "Super+F9 / Ctrl+F9 / Shift+F9|screen rotation 0 / 90 / 180|"
  "Super+Shift+B|next wallpaper|background-swap.sh"
  "Super+Shift+W|switch waybar theme|waybar swap.sh"
  "Super+Shift+Q|close focused window|kill"
  "Super+Shift+E|exit sway (confirm)|swaynag"
)

text=""
for row in "${rows[@]}"; do
  text+="$row"$'\n'
done

args=()
while IFS='|' read -r key action notes; do
  [[ -n $key ]] || continue
  args+=("$key" "$action" "$notes")
done <<<"$text"

if command -v yad >/dev/null 2>&1; then
  yad --title="$title" --width=620 --height=640 --borders=10 \
    --center --on-top --skip-taskbar --button="gtk-close:0" \
    --list --column="key" --column="action" --column="notes" "${args[@]}"
elif command -v dmenu >/dev/null 2>&1 && command -v wl-copy >/dev/null 2>&1; then
  printf '%s' "$text" | awk -F'|' '{printf "%-38s %s\n", $1, $2}' |
    dmenu -i -p "Sway keybindings" -l 30
elif command -v notify-send >/dev/null 2>&1; then
  notify-send -t 20000 "$title" "$(printf '%s' "$text" | awk -F'|' '{printf "%s\t%s\n", $1, $2}')"
else
  printf '%s\n' "$text" | awk -F'|' '{printf "%-40s %-30s %s\n", $1, $2, $3}'
fi
