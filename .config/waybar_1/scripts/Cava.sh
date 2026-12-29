#!/usr/bin/env bash
#
# Waybar "custom/cava-internal" module: stream a cava spectrum as block glyphs.
#
# Fixed from the original:
#   * it pointed at ~/.config/cava/config1, which the repository never provided,
#     so cava fell back to its defaults (ncurses mode) and the module showed
#     garbage. That config is now shipped in .config/cava/config1.
#   * `killall cava` (from ps|grep) was run unconditionally and cava was exec'd
#     even when not installed, which made waybar log a failure every interval.
#   * the whole pipeline assumed bash builtins only; it is now safe under
#     `set -u` and exits quietly when the visualizer cannot run.
set -uo pipefail

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
cava_config="$config_dir/cava/config1"

command -v cava >/dev/null 2>&1 || {
  # Nothing to render: an empty string keeps waybar from showing the module.
  printf '\n'
  exit 0
}

# Replace a stale instance (waybar restarts this script on every reload).
pkill -x cava 2>/dev/null
sleep 0.2

args=()
[[ -f $cava_config ]] && args=(-p "$cava_config")

# cava's raw ascii output looks like ";0;3;7;1"; map 0-7 to block glyphs.
exec cava "${args[@]}" | sed -u 's/;//g;s/0/▁/g;s/1/▂/g;s/2/▃/g;s/3/▄/g;s/4/▅/g;s/5/▆/g;s/6/▇/g;s/7/█/g;'
