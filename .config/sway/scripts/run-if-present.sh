#!/usr/bin/env bash
#
# Run a command only if it is actually installed, so the sway autostart drop-in
# cannot break a session on a machine where an optional program is missing
# (Brave is third-party on both distros; Ghostty is absent from Ubuntu 24.04
# unless the community PPA was added).
#
#   run-if-present.sh thunar                      # exec thunar, or no-op
#   run-if-present.sh --first ghostty kitty foot  # first installed candidate
#
# Exit status is always 0 when a program was skipped: sway treats a failed exec
# as a normal event, but the helper scripts stay readable either way.
set -uo pipefail

[[ $# -ge 1 ]] || {
  echo "usage: run-if-present.sh [--first] cmd [args...]" >&2
  exit 2
}

if [[ $1 == --first ]]; then
  shift
  for candidate in "$@"; do
    if command -v "$candidate" >/dev/null 2>&1; then
      exec "$candidate"
    fi
  done
  echo "none of these are installed: $* - skipped" >&2
  exit 0
fi

if command -v "$1" >/dev/null 2>&1; then
  exec "$@"
fi

echo "$1 is not installed - skipped" >&2
exit 0
