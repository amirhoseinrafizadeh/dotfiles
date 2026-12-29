#!/usr/bin/env bash
#
# Repository verification, as described in the README ("Verifying changes").
#
#   tools/lint.sh            check everything, exit non-zero on any failure
#   tools/lint.sh --format   rewrite the shell scripts it owns with shfmt
#
# Requirements: shellcheck, shfmt, python3. GNU Stow is optional; when present,
# the script also simulates a real stow run into a throwaway target to prove that
# nothing but .config would ever touch $HOME.
set -uo pipefail

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd -- "$repo" || exit 1

format=0
[[ ${1:-} == --format ]] && format=1

failures=0
report() { # <label> <exit-code>
  local label=$1 rc=$2
  if ((rc == 0)); then
    printf 'ok   %s\n' "$label"
  else
    printf 'FAIL %s\n' "$label"
    failures=$((failures + 1))
  fi
}

# Paths relative to the repo root, without the "./" prefix, so the exception
# lists below actually match.
mapfile -t scripts < <(
  find . -name '*.sh' -not -path './.git/*' -not -path './tools/*' -printf '%P\n' | sort
)
scripts+=(tools/lint.sh)

# Pre-existing scripts that keep their own indentation. shellcheck still gates
# them; only shfmt reformatting is waived, to avoid a whitespace-only diff.
legacy=(
  .config/rofi/launchers/launcher.sh
  .config/rofi/notifications/notifications.sh
  .config/rofi/powermenu/powermenu.sh
  .config/sway/scripts/lockman.sh
)

is_legacy() {
  local f=$1 l
  for l in "${legacy[@]}"; do
    [[ $l == "$f" ]] && return 0
  done
  return 1
}

if command -v shellcheck >/dev/null 2>&1; then
  bad=0
  for f in "${scripts[@]}"; do
    shellcheck -S warning "$f" || bad=$((bad + 1))
  done
  ((bad == 0)) || printf '%d file(s) have shellcheck findings\n' "$bad"
  report "shellcheck -S warning (${#scripts[@]} files)" "$bad"
else
  printf 'skip shellcheck (not installed)\n'
fi

if command -v shfmt >/dev/null 2>&1; then
  owned=()
  for f in "${scripts[@]}"; do
    is_legacy "$f" || owned+=("$f")
  done
  if ((format)); then
    shfmt -w -i 2 -ci "${owned[@]}" && printf 'formatted %d file(s)\n' "${#owned[@]}"
  fi
  out="$(shfmt -l -i 2 -ci "${owned[@]}")"
  [[ -n $out ]] && printf 'unformatted:\n%s\n' "$out"
  rc=0
  [[ -z $out ]] || rc=1
  report "shfmt -l -i 2 -ci (${#owned[@]} owned files)" "$rc"

  legacy_out="$(shfmt -l -i 2 -ci "${legacy[@]}")"
  if [[ -n $legacy_out ]]; then
    n="$(printf '%s\n' "$legacy_out" | grep -c .)"
    printf 'note: %d legacy file(s) keep their own indentation (run with --format to normalize)\n' "$n"
  fi
else
  printf 'skip shfmt (not installed)\n'
fi

if command -v python3 >/dev/null 2>&1; then
  jsonc_files=()
  while IFS= read -r f; do
    jsonc_files+=("$f")
  done < <(
    find .config/waybar .config/waybar_1 -maxdepth 1 \
      \( -name 'config*' -o -name 'modules*.json' \) | sort
  )
  python3 tools/check_jsonc.py "${jsonc_files[@]}"
  report "waybar JSONC parse" "$?"
else
  printf 'skip JSONC check (python3 missing)\n'
fi

if command -v stow >/dev/null 2>&1; then
  target="$(mktemp -d)"
  # Stow reports its plan (including the LINK: lines) on stderr, not stdout.
  stow_out="$(stow --dir="$repo" --target="$target" --restow --simulate --verbose=2 . 2>&1)"
  rc=$?
  rm -rf -- "$target"
  report "stow --simulate ran" "$rc"
  links="$(printf '%s\n' "$stow_out" | awk '/^LINK:/ { print $2 }')"
  if [[ $links == ".config" ]]; then
    printf 'ok   stow links only .config into $HOME\n'
  else
    printf 'FAIL stow would link: %s\n' "${links:-<nothing>}"
    failures=$((failures + 1))
  fi
else
  printf 'skip stow simulation (stow not installed)\n'
fi

if ((failures == 0)); then
  printf '\nPASS: repository verification clean\n'
else
  printf '\nFAIL: %d check(s) failed\n' "$failures"
fi
exit "$failures"
