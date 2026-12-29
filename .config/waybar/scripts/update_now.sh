#!/usr/bin/env bash
#
# Waybar "custom/updates" on-click target: run the system updater interactively
# in the calling terminal (the bar launches it as `ghostty -e update_now.sh`).
#
# Replaces the Arch-only `sudo pacman -Syu` that the old module hard-coded.
set -uo pipefail

detect_backend() {
  [[ -r /etc/os-release ]] || return 1
  local id id_like
  # shellcheck disable=SC1091
  id="$(. /etc/os-release && printf '%s' "${ID:-}")"
  # shellcheck disable=SC1091
  id_like="$(. /etc/os-release && printf '%s' "${ID_LIKE:-}")"
  case " $id $id_like " in
    *" fedora "* | *" rhel "* | *" centos "*) printf 'dnf\n' ;;
    *" ubuntu "* | *" debian "*) printf 'apt\n' ;;
    *" arch "*) printf 'pacman\n' ;;
    *) return 1 ;;
  esac
}

pause() {
  printf '\nDone. Press Enter to close. '
  read -r _ || true
}

backend="$(detect_backend)" || {
  script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
  echo "Unsupported distro: no apt/dnf/pacman backend detected." >&2
  echo "Pending updates: $("$script_dir/check_updates.sh" | head -1)"
  pause
  exit 1
}

if ! command -v sudo >/dev/null 2>&1; then
  echo "sudo is required to run system updates." >&2
  pause
  exit 1
fi

echo "Package backend: $backend"
case $backend in
  apt)
    sudo apt-get update && sudo apt-get full-upgrade
    sudo apt-get autoremove --purge
    ;;
  dnf)
    sudo dnf upgrade --refresh
    ;;
  pacman)
    sudo pacman -Syu
    ;;
esac

# Third-party runtimes that do not follow the distro package manager.
if command -v flatpak >/dev/null 2>&1; then
  echo "--- flatpak updates ---"
  flatpak update
fi
if command -v snap >/dev/null 2>&1; then
  echo "--- snap: refreshes automatically in the background (no command needed) ---"
fi

pause
