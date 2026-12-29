#!/usr/bin/env bash
# Compatibility entry point: the installer used to be reachable only through this
# name. Both Fedora and Ubuntu are supported; see install.sh --help.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/install.sh" "$@"
