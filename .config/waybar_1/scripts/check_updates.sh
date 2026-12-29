#!/usr/bin/env bash
#
# Waybar "custom/updates" module: print the number of pending system updates,
# followed by the package list used as the module tooltip.
#
# This replaces the Garuda/Arch original (which called `checkupdates`, an
# Arch-only tool that does not exist on Fedora or Ubuntu).
#
#   line 1        -> text shown in the bar (update count)
#   remaining     -> tooltip, one package per line separated by \r
#
# Backends: apt (Ubuntu/Debian), dnf (Fedora/RHEL), pacman (Arch).
# The script never needs root: every query below is read-only.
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

list_updates() { # <backend>
  case $1 in
    apt)
      # `apt list --upgradable` needs no root and never touches the dpkg lock, so it
      # is safe to run on every interval from the bar. Sample line:
      #   curl/stable 7.88.1-10+deb12u6 amd64 [upgradable from: 7.88.1-10+deb12u5]
      local upgradable
      upgradable="$(apt list --upgradable 2>/dev/null |
        awk '/\[upgradable from:/ { split($1, a, "/"); printf "%s %s\n", a[1], $2 }')"
      if [[ -n "$upgradable" ]]; then
        printf '%s\n' "$upgradable"
        return 0
      fi
      # Older apt without a parseable `list`: fall back to a read-only simulation.
      # NoLocking avoids failing while unattended-upgrades holds the lock.
      apt-get -s -o Debug::NoLocking=true -o Acquire::Languages=none upgrade 2>/dev/null |
        sed -n 's/^Inst \([^ ]*\) \[[^]]*\] (\([^ )]*\).*/\1 \2/p'
      ;;
    dnf)
      # dnf exits 100 when updates exist, which is normal - ignore the status.
      # Output columns are: name, version, repository.
      dnf -q check-update 2>/dev/null |
        awk 'NF >= 2 && $2 ~ /^[0-9][0-9a-zA-Z.+-]*$/ { printf "%s %s\n", $1, $2 }'
      ;;
    pacman)
      # checkupdates is the Arch-only tool the original script depended on: keep it
      # when present, otherwise read the sync databases directly.
      if command -v checkupdates >/dev/null 2>&1; then
        checkupdates 2>/dev/null
      else
        pacman -Qu 2>/dev/null | sed 's/ -> .*//; /\[ignored\]/d'
      fi
      ;;
  esac
}

flatpak_updates() {
  command -v flatpak >/dev/null 2>&1 || return 0
  flatpak remote-ls --updates --columns=name 2>/dev/null |
    sed '/^$/d; s/^/flatpak: /'
}

backend="$(detect_backend)" || {
  printf '0\n'
  exit 0
}

updates="$(list_updates "$backend")"
extras="$(flatpak_updates)"
combined="$(printf '%s%s' "${updates:+$updates$'\n'}" "${extras:+$extras$'\n'}")"

count=0
if [[ -n $combined ]]; then
  count="$(printf '%s\n' "$combined" | sed '/^$/d' | wc -l | tr -d ' ')"
fi

printf '%s\n' "$count"
if ((count > 0)); then
  # Keep the tooltip short; waybar renders \r as a line break.
  printf '%s' "$combined" | head -40 | tr '\n' '\r'
fi
exit 0
