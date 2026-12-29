#!/usr/bin/env bash
#
# Night light: fetch the current location and hand it to wlsunset.
# Run from sway (e.g. add `exec ~/.config/sway/scripts/light.sh` to an autostart
# drop-in). Safe to call repeatedly - it reuses an existing wlsunset instance.
#
# Fixed from the original:
#   * it called https://freegeoip.app, which was retired (the service now returns
#     an HTML "gone" page), so $latitude/$longitude came back empty and wlsunset
#     exited with a usage error at every login.
#   * the jq output was passed unquoted and still JSON-quoted ("-l \"39.1\""), so
#     a partial response crashed the script. Values are validated as numbers now.
#   * wlsunset was not installed by the Fedora package list either, so this was a
#     no-op on a fresh system. Missing tools are reported once, quietly.
set -uo pipefail

have() { command -v "$1" >/dev/null 2>&1; }

have wlsunset || {
  echo "light.sh: wlsunset is not installed (apt install wlsunset / dnf install wlsunset)" >&2
  exit 0
}
have curl || exit 0

# Do not stack instances on every reload.
if pkill -0 -x wlsunset 2>/dev/null; then
  exit 0
fi

latitude=""
longitude=""
geo_json=""
for url in \
  "https://get.geojs.io/v1/ip/geo.json" \
  "https://ipwho.is/" \
  "https://ipinfo.io/json"; do
  geo_json="$(curl -fsS --max-time 10 "$url" 2>/dev/null)" && [[ -n "$geo_json" ]] && break
done
if [[ -z "$geo_json" ]]; then
  echo "light.sh: no geolocation provider reachable; using a fixed fallback" >&2
  latitude=39.10
  longitude=-94.58 # Kansas City, MO
else
  have jq || {
    # Crude but dependency-free extraction for the two keys we need.
    latitude="$(printf '%s' "$geo_json" |
      grep -oE '"(latitude|loc)"[^,}]*' | head -1 | grep -oE '[-0-9]+\.?[0-9]*' | head -1)"
    longitude="$(printf '%s' "$geo_json" |
      grep -oE '"(longitude|loc)"[^,}]*' | head -1 | grep -oE '[-0-9]+\.?[0-9]*' | tail -1)"
  }
  if have jq; then
    latitude="$(printf '%s' "$geo_json" | jq -r '.latitude // (.loc | split(",")[0]) // empty')"
    longitude="$(printf '%s' "$geo_json" | jq -r '.longitude // (.loc | split(",")[1]) // empty')"
  fi
fi

number='^-?[0-9]+(\.[0-9]+)?$'
if [[ ! $latitude =~ $number || ! $longitude =~ $number ]]; then
  echo "light.sh: could not parse coordinates (got lat='$latitude' lon='$longitude')" >&2
  exit 0
fi

exec wlsunset -l "$latitude" -L "$longitude"
