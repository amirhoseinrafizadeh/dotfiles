#!/usr/bin/env bash
#
# Start a terminal emulator, preferring the one this configuration targets.
#
# sway/config.d sets $term = ghostty. Ghostty is not packaged for Ubuntu 24.04
# unless the community PPA was accepted during install, which left Super+Enter and
# the autostart window dead. This helper walks the terminals that are actually
# configured in this repo (ghostty, kitty) and then the common Wayland ones.
#
# Usage:
#   launch-terminal.sh                 # plain shell
#   launch-terminal.sh -e COMMAND...   # run COMMAND in the new terminal
set -uo pipefail

command_args=()
if [[ ${1:-} == -e ]]; then
  shift
  [[ $# -gt 0 ]] || {
    echo "-e needs a command" >&2; exit 2
  }
  command_args=("$@")
fi

for candidate in ghostty kitty foot alacritty weston-terminal gnome-terminal; do
  command -v "$candidate" >/dev/null 2>&1 || continue
  if ((${#command_args[@]} == 0)); then
    exec "$candidate"
  fi
  case $candidate in
    ghostty) exec ghostty -e "${command_args[@]}" ;;
    kitty) exec kitty -- "${command_args[@]}" ;;
    foot) exec foot -e "${command_args[@]}" ;;
    alacritty) exec alacritty -e "${command_args[@]}" ;;
    weston-terminal) exec weston-terminal -e "${command_args[0]}" ;;
    *) exec gnome-terminal -- "${command_args[@]}" ;;
  esac
done

echo "no terminal emulator found (tried ghostty, kitty, foot, alacritty, weston-terminal, gnome-terminal)" >&2
exit 0
