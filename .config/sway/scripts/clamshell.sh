#!/usr/bin/env bash
#
# Clamshell mode: disable the built-in panel when the lid closes, re-enable it
# when the lid opens. Called from sway/config.d/clamshell.conf.
#
# Fixed from the original, which (a) hard-coded the path /proc/acpi/button/lid/LID
# (real kernels name it LID0, LID1, ...) and (b) passed the literal placeholder
# `output <eDP-1>` to swaymsg, which is a syntax error. The output names are now
# discovered at runtime, and every swaymsg call is quoted.
set -uo pipefail

command -v swaymsg >/dev/null 2>&1 || exit 0

# Locate the lid state file; the directory name is not portable.
lid_state=""
for f in /proc/acpi/button/lid/*/state; do
  if [[ -r $f ]]; then
    lid_state=$f
    break
  fi
done
if [[ -z $lid_state ]]; then
  # No ACPI lid device (desktop, or a kernel without the proc interface).
  exit 0
fi

# Internal panel name: prefer the first eDP/LVDS output reported by sway.
laptop_output="$(swaymsg -t get_outputs 2>/dev/null |
  sed -n 's/.*"name": *"\(eDP-[0-9]*\|LVDS-[0-9]*\)".*/\1/p' | head -1)"
[[ -n "$laptop_output" ]] || exit 0

if grep -q 'open' "$lid_state" 2>/dev/null; then
  swaymsg "output $laptop_output enable"
else
  # Keep focus on a real output before disabling the panel, otherwise sway moves
  # it to a nonexistent workspace.
  swaymsg "output $laptop_output disable"
fi
exit 0
