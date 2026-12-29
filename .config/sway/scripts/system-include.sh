#!/usr/bin/env bash
#
# Print the sway include pattern(s) that are valid on *this* distribution.
#
# Fedora's sway ships a config pre-processor (/usr/libexec/sway/layered-include)
# that merges /usr/share/sway/config.d, /etc/sway/config.d and the user's
# config.d, with later directories overriding earlier ones by file name.
# Ubuntu/Debian's sway does not ship that helper, and calling it unconditionally
# makes sway abort the include with "Unable to open file".
#
# Output rules (see sway-config(5)):
#   * sway runs the substitution with sh and passes the result to `include`
#   * an empty result is a hard error, so we must always print at least one
#     existing glob - repeating an already-included file is silently ignored
#   * paths are printed unquoted and must contain no spaces
set -uo pipefail

user_config_d="${XDG_CONFIG_HOME:-$HOME/.config}/sway/config.d/*.conf"
layered=/usr/libexec/sway/layered-include

if [[ -x "$layered" ]]; then
  # Fedora: let the distro helper resolve the layered set (user dir wins).
  out="$("$layered" "/usr/share/sway/config.d/*.conf" "/etc/sway/config.d/*.conf" "$user_config_d" 2>/dev/null)"
  if [[ -n "$out" ]]; then
    printf '%s' "$out"
    exit 0
  fi
fi

# Any other distro: include drop-ins only where they actually exist, so sway
# never sees a glob that matches nothing. /etc and /usr drop-ins are system
# defaults (keyboard/screenshot bindings); the user's own config.d is already
# included by ~/.config/sway/config, and sway ignores a duplicate include.
for pattern in "/etc/sway/config.d/*.conf" "/usr/share/sway/config.d/*.conf" "$user_config_d"; do
  if compgen -G "$pattern" >/dev/null 2>&1; then
    printf '%s' "$pattern"
    exit 0
  fi
done

# No system drop-ins and no user drop-ins: point at the main config, which
# always exists and is silently skipped because sway has already included it.
printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/sway/config"
