#!/usr/bin/env bash
#
# Auto-rotate the internal panel from the accelerometer exposed by
# iio-sensor-proxy over D-Bus. Optional; nothing calls it from the shipped sway
# config, but it is kept working so `exec ~/.config/sway/scripts/auto-rotate.sh`
# can be added by hand.
#
# Fixed from the original:
#   * it called `sway-output`, which is not a command - that is the name of
#     sway's output *man page*. The real command is `swaymsg output <name> rotate <deg>`.
#   * it waited forever on /usr/bin/iio-sensor-proxy. That path is wrong on both
#     target distros (Fedora and Ubuntu install the daemon under /usr/libexec),
#     and waiting on a file instead of the D-Bus name means the loop never ends on
#     a machine without an accelerometer. It now polls the D-Bus property and
#     gives up after ~5 minutes.
#   * it re-applied a rotation every second. It now only acts on a change.
set -uo pipefail

command -v swaymsg >/dev/null 2>&1 || exit 0
command -v gdbus >/dev/null 2>&1 || exit 0

BUS=net.hadess.SensorProxy
OBJ=/net/hadess/SensorProxy
IFACE=net.hadess.SensorProxy

get_orientation() {
  # gdbus prints ('right-up', true) - take the first quoted token.
  gdbus call --system --dest "$BUS" --object-path "$OBJ" \
    --method org.freedesktop.DBus.Properties.Get "$IFACE" AccelerometerOrientation 2>/dev/null |
    awk -F"'" 'NF > 1 { print $2; exit }'
}

# iio-sensor-proxy needs a moment to claim its name after the session starts.
tries=0
orientation=""
while [[ -z "$orientation" ]]; do
  tries=$((tries + 1))
  ((tries > 60)) && exit 0 # no accelerometer on this machine
  orientation="$(get_orientation)"
  [[ -n "$orientation" ]] || sleep 5
done

laptop_output="$(swaymsg -t get_outputs 2>/dev/null |
  awk '/"name"/ && /"(eDP|LVDS)-/ { gsub(/[",:]/, ""); print $2; exit }')"
[[ -n "$laptop_output" ]] || exit 0

previous=""
while true; do
  orientation="$(get_orientation)"
  if [[ -n "$orientation" && "$orientation" != "$previous" ]]; then
    case "$orientation" in
      normal) swaymsg "output $laptop_output rotate normal" >/dev/null ;;
      inverted) swaymsg "output $laptop_output rotate inverted" >/dev/null ;;
      left-up) swaymsg "output $laptop_output rotate right" >/dev/null ;;
      right-up) swaymsg "output $laptop_output rotate left" >/dev/null ;;
      *) swaymsg "output $laptop_output rotate normal" >/dev/null ;;
    esac
    previous="$orientation"
  fi
  sleep 1
done
