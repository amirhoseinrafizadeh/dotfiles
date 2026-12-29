#!/usr/bin/env bash
#
# Dotfiles installer for Fedora and Ubuntu LTS.
#
#   ./install.sh [options]
#
# Options:
#   -n, --dry-run       print the commands instead of running them
#   -y, --yes           assume yes for the prompts this script asks
#       --skip-docker   do not install or configure Docker Engine
#       --skip-go       do not install the Go toolchain or Go packages
#       --skip-fonts    do not download Nerd Fonts
#       --skip-fallback do not fetch GitHub/PPA fallbacks for missing tools
#       --with-brave    also install the Brave browser (third-party apt/dnf repo)
#   -h, --help          show this help
#
# Environment knobs:
#   GO_MIN_VERSION   minimum acceptable Go toolchain version (default 1.24.0)
#   GO_VERSION       force a specific Go version, e.g. 1.27.5
#   NVIM_MIN_VERSION minimum acceptable Neovim version       (default 0.10.0)
#
# The script is safe to re-run: package and service operations are idempotent,
# existing configs are backed up before linking, and links already owned by
# this checkout are left in place. Fish is installed as a package only; no Fish
# configuration is managed.
# Installer helpers below are invoked by name (ensure_version, trap EXIT), and
# some printf strings intentionally keep $HOME literal.
# shellcheck disable=SC2329,SC2016
set -euo pipefail

# ---------------------------------------------------------------- helpers
BOLD=$'\e[1m' GREEN=$'\e[32m' YELLOW=$'\e[33m' RED=$'\e[31m' RESET=$'\e[0m'
step() { printf '\n%s==>%s %s%s%s\n' "$GREEN" "$RESET" "$BOLD" "$*" "$RESET"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '    %s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
die() {
  printf '%sx%s %s\n' "$RED" "$RESET" "$*" >&2
  exit 1
}
die_usage() {
  printf '%sx%s %s (try --help)\n' "$RED" "$RESET" "$1" >&2
  exit 2
}
have() { command -v "$1" >/dev/null 2>&1; }

# Wrap every mutating command so --dry-run really changes nothing.
run() {
  if ((DRY_RUN)); then
    printf '    [dry-run] %s\n' "$*"
    return 0
  fi
  "$@"
}

confirm() { # <prompt>
  ((ASSUME_YES)) && return 0
  [[ -t 0 ]] || return 1
  local reply
  printf '    %s [y/N] ' "$1"
  read -r reply
  [[ $reply =~ ^[Yy]([Ee][Ss])?$ ]]
}

# Vercmp A B -> -1 | 0 | 1 ; ver_ge A B -> true when A >= B.
vercmp() {
  local a=$1 b=$2
  local -a av=() bv=()
  IFS=. read -ra av <<<"$a"
  IFS=. read -ra bv <<<"$b"
  local i x y
  for ((i = 0; i < ${#av[@]} || i < ${#bv[@]}; i++)); do
    x=${av[i]:-0}
    y=${bv[i]:-0}
    x=${x//[^0-9]/}
    y=${y//[^0-9]/}
    x=${x:-0}
    y=${y:-0}
    if ((10#$x > 10#$y)); then
      printf '1\n'
      return 0
    elif ((10#$x < 10#$y)); then
      printf -- '-1\n'
      return 0
    fi
  done
  printf '0\n'
}

# in_group <group> [user] -> true when the user belongs to the group.
in_group() {
  local grp=$1 user=${2:-$USER_NAME} groups
  groups=" $(id -nG "$user" 2>/dev/null) "
  [[ $groups == *" $grp "* ]]
}
ver_ge() { [[ $(vercmp "$1" "$2") != "-1" ]]; }

# Pick the version out of a --version banner ("commit=x version: 0.69.0").
extract_version() { printf '%s' "$1" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | tail -1; }

# ---------------------------------------------------------------- options
DRY_RUN=0 ASSUME_YES=0
SKIP_DOCKER=0 SKIP_GO=0 SKIP_FONTS=0 SKIP_FALLBACK=0 WITH_BRAVE=0
GO_MIN_VERSION="${GO_MIN_VERSION:-1.24.0}"
GO_PREFERRED_VERSION="${GO_VERSION:-}"
GO_FALLBACK_VERSION="1.27.5" # last version verified by the maintainer
NVIM_MIN_VERSION="${NVIM_MIN_VERSION:-0.10.0}"

while (($#)); do
  case "$1" in
    -n | --dry-run) DRY_RUN=1 ;;
    -y | --yes) ASSUME_YES=1 ;;
    --skip-docker) SKIP_DOCKER=1 ;;
    --skip-go) SKIP_GO=1 ;;
    --skip-fonts) SKIP_FONTS=1 ;;
    --skip-fallback) SKIP_FALLBACK=1 ;;
    --with-brave) WITH_BRAVE=1 ;;
    -h | --help)
      sed -n '3,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die_usage "unknown option: $1" ;;
  esac
  shift
done

# ---------------------------------------------------------------- setup
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
[[ -d "$REPO_DIR/.config" && -f "$REPO_DIR/.stow-local-ignore" ]] ||
  die "run this script from a dotfiles checkout (missing .config or .stow-local-ignore in $REPO_DIR)"
GO_PKG_FILE="${GO_PKG_FILE:-$REPO_DIR/go-packages.txt}"
USER_NAME="${SUDO_USER:-${USER:-$(id -un)}}"
USER_HOME="$(getent passwd "$USER_NAME" | cut -d: -f6)"
[[ -n "$USER_HOME" ]] || USER_HOME="$HOME"
SUDO=()
if ((EUID != 0)); then
  have sudo || die "sudo is needed to install packages"
  SUDO=(sudo)
fi
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64) DEB_ARCH=amd64 GO_ARCH=amd64 ;;
  aarch64 | arm64) DEB_ARCH=arm64 GO_ARCH=arm64 ;;
  *) die "unsupported architecture: $ARCH" ;;
esac
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-install.XXXXXX")"
cleanup() { rm -rf -- "$TMP_DIR"; }
trap cleanup EXIT

FALLBACKS=() # tools installed from GitHub/PPAs instead of the distro
NOTES=()     # manual steps to print at the end
FAILED_REQ=()

download() { # <url> <dest>
  local url=$1 dest=$2
  if ((DRY_RUN)); then
    printf '    [dry-run] curl %s -> %s\n' "$url" "$(basename -- "$dest")"
    return 0
  fi
  info "downloading $(basename -- "$dest")"
  curl -fL --retry 3 --connect-timeout 20 --max-time 600 -o "$dest" "$url"
}

note() { NOTES+=("$*"); }

# ---------------------------------------------------------------- 1. OS check
step "Checking operating system"
[[ -r /etc/os-release ]] || die "can't detect the distro (/etc/os-release missing)"
# shellcheck disable=SC1091 # supplied by the distribution
. /etc/os-release
DISTRO_ID="${ID:-unknown}"
PRETTY="${PRETTY_NAME:-$DISTRO_ID}"
VERSION="${VERSION_ID:-0}"

case "$DISTRO_ID" in
  fedora) PKG=dnf ;;
  ubuntu) PKG=apt ;;
  debian)
    PKG=apt
    warn "Debian detected; using the apt code path (validated against Ubuntu LTS)"
    ;;
  *)
    case "${ID_LIKE:-}" in
      *debian* | *ubuntu*) PKG=apt ;;
      *rhel* | *fedora*) PKG=dnf ;;
      *) die "unsupported distro: $PRETTY (expected Fedora or Ubuntu)" ;;
    esac
    ;;
esac
CODENAME="${VERSION_CODENAME:-}"
info "$PRETTY -> $PKG${CODENAME:+ ($CODENAME)}"
if [[ $DISTRO_ID == ubuntu ]] && ! ver_ge "$VERSION" 22.04; then
  warn "Ubuntu $VERSION predates the supported baseline (22.04); some fallbacks may not apply"
fi
((DRY_RUN)) && info "dry run: no changes will be made"

mark_missing() { printf '%s\n' "$1" >>"$TMP_DIR/missing.txt"; }

# ---------------------------------------------------------------- 2. package layer
# Canonical name -> distro package name. Anything not listed passes through,
# which keeps the package lists readable.
pkg_name() {
  case "$PKG:$1" in
    apt:fd) printf 'fd-find\n' ;;
    apt:xz) printf 'xz-utils\n' ;;
    apt:fontawesome) printf 'fonts-font-awesome\n' ;;
    apt:firacode) printf 'fonts-firacode\n' ;;
    apt:nerdfonts-hack) printf 'fonts-hack-ttf\n' ;;
    apt:networkmanager) printf 'network-manager\n' ;;
    apt:networkmanager-applet) printf 'network-manager-gnome\n' ;;
    apt:notify) printf 'libnotify-bin\n' ;;
    apt:pactl) printf 'pulseaudio-utils\n' ;;
    apt:wlogout) printf 'wlogout\n' ;;
    apt:gh) printf 'gh\n' ;;
    dnf:fd) printf 'fd-find\n' ;;
    dnf:xz) printf 'xz\n' ;;
    dnf:fontawesome) printf 'fontawesome-fonts\n' ;;
    dnf:firacode) printf 'fira-fonts\n' ;;
    dnf:nerdfonts-hack) printf 'hack-fonts\n' ;;
    dnf:networkmanager) printf 'NetworkManager\n' ;;
    dnf:networkmanager-applet) printf 'network-manager-applet\n' ;;
    dnf:notify) printf 'libnotify\n' ;;
    dnf:pactl) printf 'pulseaudio-utils\n' ;;
    dnf:wlogout) printf 'wlogout\n' ;;
    dnf:gh) printf 'gh\n' ;;
    *) printf '%s\n' "$1" ;;
  esac
}

pkg_installed() {
  local p
  p="$(pkg_name "$1")"
  case $PKG in
    dnf) rpm -q "$p" >/dev/null 2>&1 ;;
    apt) [[ "$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)" == "install ok installed" ]] ;;
  esac
}

pkg_available() {
  local p
  p="$(pkg_name "$1")"
  pkg_installed "$1" && return 0
  case $PKG in
    dnf) dnf -q list available "$p" >/dev/null 2>&1 ;;
    apt) [[ "$(apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/{print $2}')" != "(none)" ]] ;;
  esac
}

install_pkgs() { # <canonical names...>
  local p real=() missing=()
  for p in "$@"; do
    if pkg_available "$p"; then
      real+=("$(pkg_name "$p")")
    else
      missing+=("$p")
    fi
  done
  if ((${#missing[@]})); then
    warn "not in the $PKG repositories: ${missing[*]}"
    for p in "${missing[@]}"; do mark_missing "$p"; done
  fi
  ((${#real[@]})) || return 0
  case $PKG in
    dnf) run "${SUDO[@]}" dnf install -y "${real[@]}" ;;
    apt)
      run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "${real[@]}"
      ;;
  esac
  return 0
}

# ---------------------------------------------------------------- 3. distro bootstrap
step "Preparing the package manager"
if [[ $PKG == apt ]]; then
  run "${SUDO[@]}" apt-get update
  install_pkgs ca-certificates curl wget gnupg lsb-release software-properties-common
  if grep -Rqs -- 'universe' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null; then
    info "universe is already enabled"
  elif have add-apt-repository; then
    info "enabling the universe component"
    run "${SUDO[@]}" add-apt-repository -y universe
    run "${SUDO[@]}" apt-get update
  else
    warn "could not enable universe (software-properties-common missing)"
    note "enable the universe component: sudo add-apt-repository universe && sudo apt update"
  fi
else
  install_pkgs curl ca-certificates dnf-plugins-core
fi

# ---------------------------------------------------------------- 4. packages
step "Installing core CLI packages"
CORE_PKGS=(
  git gh stow fish tmux neovim kitty fastfetch fzf zoxide ripgrep fd bat
  curl wget unzip zip tar xz jq htop which file python3 nodejs npm shellcheck
)
install_pkgs "${CORE_PKGS[@]}"
info "git, gh, stow, fish, tmux, neovim, kitty, fastfetch, fzf, zoxide,"
info "ripgrep, fd, bat, jq, htop, python3, nodejs, shellcheck"

step "Installing Wayland / Sway packages"
WAYLAND_PKGS=(
  sway swaylock swayidle swaybg waybar rofi dunst wl-clipboard grim slurp
  brightnessctl pamixer pipewire pipewire-pulse wireplumber autotiling cliphist
  yad mpc mpd networkmanager networkmanager-applet iio-sensor-proxy
  pavucontrol thunar wtype playerctl wlogout notify pactl xdg-utils xdg-user-dirs
  cava wlsunset fontawesome adwaita-icon-theme fontconfig
)
install_pkgs "${WAYLAND_PKGS[@]}"
info "sway, swaylock/idle/bg, waybar, rofi, dunst, wl-clipboard, grim, slurp,"
info "brightnessctl, pamixer, pipewire, autotiling, cliphist, yad, mpd/mpc,"
info "pavucontrol, thunar, wtype, playerctl, network-manager, cava, wlsunset, icon themes"

# Ubuntu's fd-find installs the binary as fd-find/fd-fd; make `fd` resolvable.
if ! have fd; then
  for alt in fd-find fdfd; do
    if have "$alt"; then
      run mkdir -p -- "$USER_HOME/.local/bin"
      run ln -sf -- "$(command -v "$alt")" "$USER_HOME/.local/bin/fd"
      info "linked $alt -> ~/.local/bin/fd"
      break
    fi
  done
fi

# ---------------------------------------------------------------- 5. fallbacks
# Ubuntu LTS archives lag on several fast-moving TUI tools. Install the upstream
# build when the archive copy is missing or older than the config expects.
ensure_version() { # <name> <cmd> <min_version> <installer_fn>
  local name=$1 cmd=$2 min=$3 fn=$4 current
  if have "$cmd"; then
    current="$(extract_version "$("$cmd" --version 2>/dev/null | head -3 || true)")"
    if [[ -z "$current" ]]; then
      info "$name is installed (version unreadable); leaving it alone"
      return 0
    fi
    if ver_ge "$current" "$min"; then
      info "$name $current satisfies the minimum ($min)"
      return 0
    fi
    info "$name $current is older than the required $min"
  else
    info "$name is not installed"
  fi
  if ((SKIP_FALLBACK)); then
    warn "skipping the fallback for $name (--skip-fallback)"
    mark_missing "$name"
    return 0
  fi
  if "$fn"; then
    ((DRY_RUN)) || FALLBACKS+=("$name")
  else
    warn "could not install $name automatically"
    mark_missing "$name (manual install)"
  fi
}

install_neovim_binary() {
  local tag tarball
  tag="$(github_latest_tag neovim/neovim)"
  tag="${tag:-v0.11.2}"
  tarball="$TMP_DIR/nvim-$tag-linux-$DEB_ARCH.tar.gz"
  download "https://github.com/neovim/neovim/releases/download/$tag/nvim-linux-$DEB_ARCH.tar.gz" "$tarball" || return 1
  run "${SUDO[@]}" rm -rf /opt/nvim
  run "${SUDO[@]}" mkdir -p -- /opt/nvim
  run "${SUDO[@]}" tar -xzf "$tarball" -C /opt/nvim --strip-components=1
  run "${SUDO[@]}" ln -sfn -- /opt/nvim/bin/nvim /usr/local/bin/nvim
  info "neovim $tag installed in /opt/nvim (symlinked to /usr/local/bin/nvim)"
}

install_lazygit_binary() {
  local tag ver tarball
  tag="$(github_latest_tag jesseduffield/lazygit)"
  tag="${tag:-v0.45.2}"
  ver="${tag#v}"
  tarball="$TMP_DIR/lazygit_${ver}_linux_${GO_ARCH}.tar.gz"
  download "https://github.com/jesseduffield/lazygit/releases/download/$tag/lazygit_${ver}_linux_${GO_ARCH}.tar.gz" "$tarball" || return 1
  run tar -xzf "$tarball" -C "$TMP_DIR" lazygit
  run "${SUDO[@]}" install -m 0755 -- "$TMP_DIR/lazygit" /usr/local/bin/lazygit
  info "lazygit $ver installed in /usr/local/bin"
}

install_yazi_binary() {
  local tag arch base
  tag="$(github_latest_tag sxyazi/yazi)"
  tag="${tag:-v0.4.3}"
  if [[ $GO_ARCH == arm64 ]]; then arch=aarch64; else arch=x86_64; fi
  base="yazi-$arch-unknown-linux-gnu"
  if [[ $PKG == apt ]]; then
    download "https://github.com/sxyazi/yazi/releases/download/$tag/$base.deb" "$TMP_DIR/$base.deb" || return 1
    run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "$TMP_DIR/$base.deb"
  else
    download "https://github.com/sxyazi/yazi/releases/download/$tag/$base.zip" "$TMP_DIR/$base.zip" || return 1
    run unzip -o -q "$TMP_DIR/$base.zip" -d "$TMP_DIR/yazi"
    while IFS= read -r -d '' bin; do
      run "${SUDO[@]}" install -m 0755 -- "$bin" "/usr/local/bin/$(basename -- "$bin")"
    done < <(find "$TMP_DIR/yazi" -type f \( -name yazi -o -name ya \) -print0)
  fi
  info "yazi $tag installed"
}

install_fastfetch_upstream() {
  local tag
  tag="$(github_latest_tag fastfetch-cli/fastfetch)"
  tag="${tag:-2.0.0}"
  if [[ $PKG == apt ]]; then
    download "https://github.com/fastfetch-cli/fastfetch/releases/download/$tag/fastfetch-linux-$DEB_ARCH.deb" "$TMP_DIR/fastfetch.deb" || return 1
    run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y "$TMP_DIR/fastfetch.deb"
    info "fastfetch $tag installed from the upstream .deb"
    note "fastfetch from GitHub is not tracked by apt; re-run ./install.sh to update it"
  else
    return 1
  fi
}

install_ghostty() {
  # Ubuntu carries ghostty in the archive from 26.04. On 24.04 the community PPA
  # is the only prebuilt option (Ghostty 1.3.x; 1.4+ needs GTK 4.18).
  if [[ $PKG == apt ]] && have add-apt-repository; then
    if confirm "add ppa:mkasberg/ghostty-ubuntu to install ghostty?"; then
      run "${SUDO[@]}" add-apt-repository -y ppa:mkasberg/ghostty-ubuntu
      run "${SUDO[@]}" apt-get update
      if run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y ghostty; then
        info "ghostty installed from ppa:mkasberg/ghostty-ubuntu"
        return 0
      fi
    fi
    warn "ghostty not installed. Options: the PPA above, the community AppImage"
    warn "(https://github.com/ghostty-org/ghostty/discussions -> Linux binaries), or build from source."
    return 1
  fi
  warn "no prebuilt ghostty for this platform; see the README for the AppImage/source options"
  return 1
}

install_cliphist_binary() {
  local tag
  tag="$(github_latest_tag sentriz/cliphist)"
  tag="${tag:-v0.6.1}"
  download "https://github.com/sentriz/cliphist/releases/download/$tag/$tag-linux-$GO_ARCH" "$TMP_DIR/cliphist" || return 1
  run "${SUDO[@]}" install -m 0755 -- "$TMP_DIR/cliphist" /usr/local/bin/cliphist
  info "cliphist $tag installed in /usr/local/bin"
}

github_latest_tag() { # <owner/repo>
  curl -fsSL --max-time 30 "https://api.github.com/repos/$1/releases/latest" 2>/dev/null |
    grep -oP '"tag_name":\s*"\K[^"]+' | head -1
}

step "Checking tools Ubuntu LTS ships too old (or not at all)"
ensure_version neovim nvim "$NVIM_MIN_VERSION" install_neovim_binary
ensure_version lazygit lazygit 0.40 install_lazygit_binary
ensure_version yazi yazi 0.3 install_yazi_binary
ensure_version cliphist cliphist 0.6 install_cliphist_binary
ensure_version fastfetch fastfetch 2.0 install_fastfetch_upstream
ensure_version ghostty ghostty 1.0 install_ghostty

# ---------------------------------------------------------------- 6. Docker
if ((SKIP_DOCKER)); then
  step "Skipping Docker (--skip-docker)"
else
  step "Installing Docker Engine + Compose"
  install_pkgs curl ca-certificates
  if [[ $PKG == apt ]]; then
    if [[ ! -f /etc/apt/keyrings/docker.gpg ]]; then
      run "${SUDO[@]}" mkdir -p -- /etc/apt/keyrings
      download "https://download.docker.com/linux/ubuntu/gpg" "$TMP_DIR/docker.gpg" ||
        die "could not fetch the Docker signing key"
      run "${SUDO[@]}" gpg --batch --yes --dearmor -o /etc/apt/keyrings/docker.gpg "$TMP_DIR/docker.gpg"
      run "${SUDO[@]}" chmod a+r /etc/apt/keyrings/docker.gpg
      info "installed the Docker signing key"
    else
      info "Docker signing key already present"
    fi
    if [[ ! -f /etc/apt/sources.list.d/docker.list ]]; then
      printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu %s stable\n' \
        "$DEB_ARCH" "${CODENAME:-noble}" >"$TMP_DIR/docker.list"
      run "${SUDO[@]}" install -m 0644 -- "$TMP_DIR/docker.list" /etc/apt/sources.list.d/docker.list
      info "added the Docker apt repository (${CODENAME:-$DISTRO_ID})"
    else
      info "Docker apt repo already configured"
    fi
    run "${SUDO[@]}" apt-get update
    run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y \
      docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  else
    if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]]; then
      run "${SUDO[@]}" dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
      info "added the Docker Fedora repo"
    else
      info "Docker Fedora repo already configured"
    fi
    run "${SUDO[@]}" dnf install -y \
      docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi
  info "docker-ce, docker-ce-cli, containerd.io, docker-buildx-plugin, docker-compose-plugin"

  run "${SUDO[@]}" systemctl enable --now docker
  info "docker service enabled and started"

  # WARNING: membership in the 'docker' group is root-equivalent: any member can
  # start a privileged container that mounts / and runs chroot. Only add users
  # you trust. Log out and back in (or 'newgrp docker') for it to take effect.
  if ! getent group docker >/dev/null 2>&1; then
    warn "the docker group is missing; the package may not have installed"
    note "docker group missing - verify the Docker packages installed cleanly"
  elif in_group docker; then
    info "user $USER_NAME is already in the docker group"
  else
    run "${SUDO[@]}" usermod -aG docker "$USER_NAME"
    info "added user $USER_NAME to the docker group (log out and back in)"
  fi
fi

# ---------------------------------------------------------------- 7. Brave (opt-in)
if ((WITH_BRAVE)); then
  step "Installing the Brave browser"
  if have brave-browser; then
    info "brave-browser is already installed"
  elif [[ $PKG == apt ]]; then
    download "https://linux.brave.com/archive/apt_keys/GPG-KEY-brave" "$TMP_DIR/brave.gpg" ||
      warn "could not fetch the Brave signing key"
    if [[ -f "$TMP_DIR/brave.gpg" ]]; then
      run "${SUDO[@]}" install -m 0644 -- "$TMP_DIR/brave.gpg" /etc/apt/keyrings/brave.gpg
      printf 'deb [signed-by=/etc/apt/keyrings/brave.gpg arch=%s] https://linux.brave.com/archive brave Releases\n' "$DEB_ARCH" >"$TMP_DIR/brave.list"
      run "${SUDO[@]}" install -m 0644 -- "$TMP_DIR/brave.list" /etc/apt/sources.list.d/brave-browser.list
      run "${SUDO[@]}" apt-get update
      run "${SUDO[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y brave-browser
    fi
  else
    run "${SUDO[@]}" dnf install -y 'https://dl.brave.com/install/rpm-chromium/brave-browser.rpm' ||
      warn "install Brave manually: see https://brave.com/linux/"
  fi
  info "brave-browser is launched by sway/config.d/autostart-applications.conf"
fi

# ---------------------------------------------------------------- 8. groups
step "Checking Wayland user groups"
# systemd-logind grants the active seat access to input/drm devices on both
# distros, so these groups are belt-and-braces for GPU/render and sensor access.
# A group that does not exist on the system is skipped rather than fatal.
for grp in video input render; do
  if ! getent group "$grp" >/dev/null 2>&1; then
    info "no '$grp' group on this system; skipping"
    continue
  fi
  if in_group "$grp"; then
    info "$USER_NAME is already in '$grp'"
  else
    run "${SUDO[@]}" usermod -aG "$grp" "$USER_NAME"
    info "added $USER_NAME to '$grp'"
    note "group '$grp': log out and back in for it to apply"
  fi
done

# ---------------------------------------------------------------- 9. fonts
step "Installing Nerd Fonts"
font_installed() {
  have fc-list || return 1
  fc-list 2>/dev/null | grep -i "$1" >/dev/null
}

install_nerd_font() { # <release asset> <fc-list pattern>
  local family=$1 pattern=$2 zip
  if font_installed "$pattern"; then
    info "$pattern already installed"
    return 0
  fi
  if ((SKIP_FONTS)); then
    warn "skipping $pattern (--skip-fonts)"
    return 0
  fi
  zip="$TMP_DIR/$family.zip"
  download "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$family.zip" "$zip" || return 1
  run mkdir -p -- "$USER_HOME/.local/share/fonts/nerd-fonts"
  run unzip -o -q "$zip" -d "$USER_HOME/.local/share/fonts/nerd-fonts"
  info "$pattern installed into ~/.local/share/fonts/nerd-fonts"
  ((DRY_RUN)) || FALLBACKS+=("$pattern")
}
# These exact families are referenced by the configs:
#   ghostty -> "Hack Nerd Font"      kitty    -> "JetBrainsMono Nerd Font Mono"
#   swaylock -> "Hack Nerd Font Mono" dunstrc -> "Fira Sans, Hack Nerd Font, Font Awesome 7 Free"
if pkg_available fontconfig; then install_pkgs fontconfig; fi
install_nerd_font Hack "Hack Nerd Font" || warn "could not install Hack Nerd Font"
install_nerd_font JetBrainsMono "JetBrainsMono Nerd Font" ||
  warn "could not install JetBrainsMono Nerd Font (kitty falls back to its built-in font)"
if ! font_installed "Fira Sans"; then
  install_pkgs firacode
  note "dunstrc lists 'Fira Sans' first: install fonts-firacode (apt) / fira-fonts (dnf) if glyphs look wrong"
fi
if ! font_installed "Font Awesome"; then
  install_pkgs fontawesome
fi

# ---------------------------------------------------------------- 10. Go
GO_ROOT="${GO_INSTALL_DIR:-/usr/local/go}"

install_go() {
  local current="" go_bin="" want tarball url sha
  if [[ -x "$GO_ROOT/bin/go" ]]; then
    go_bin="$GO_ROOT/bin/go"
  elif have go; then
    go_bin="$(command -v go)"
  fi
  if [[ -n "$go_bin" ]]; then
    current="$(extract_version "$("$go_bin" version 2>/dev/null | awk '{print $3}')")"
    if [[ -n "$current" ]] && ver_ge "$current" "$GO_MIN_VERSION"; then
      info "Go $current already satisfies the minimum ($GO_MIN_VERSION); skipping"
      return 0
    fi
    info "found Go ${current:-unknown} (< $GO_MIN_VERSION); installing a newer toolchain"
  fi

  want="$GO_PREFERRED_VERSION"
  if [[ -z "$want" ]]; then
    want="$(curl -fsSL --max-time 20 'https://go.dev/VERSION?m=text' 2>/dev/null |
      head -1 | sed 's/^go//' | grep -oE '^[0-9]+(\.[0-9]+)*$')" || want=""
  fi
  if [[ -z "$want" ]]; then
    want="$GO_FALLBACK_VERSION"
    warn "could not query go.dev for the latest version; using the pinned $want"
  fi

  tarball="go$want.linux-$GO_ARCH.tar.gz"
  url="https://dl.google.com/go/$tarball"
  download "$url" "$TMP_DIR/$tarball" || return 1

  # Checksum: go.dev publishes <file>.sha256; fall back to the JSON index.
  sha="$(curl -fsSL --max-time 20 "$url.sha256" 2>/dev/null | tr -d '[:space:]')" || sha=""
  if [[ -z "$sha" ]] && have jq; then
    sha="$(curl -fsSL --max-time 30 'https://go.dev/dl/?mode=json' 2>/dev/null |
      jq -r --arg v "go$want" --arg f "$tarball" \
        '.[] | select(.version==$v) | .files[] | select(.filename==$f) | .sha256' 2>/dev/null |
      grep -E '^[0-9a-f]{64}$' | head -1)" || sha=""
  fi
  if [[ -n "$sha" ]]; then
    if ((DRY_RUN)); then
      info "[dry-run] would verify sha256 $sha"
    elif printf '%s  %s\n' "$sha" "$TMP_DIR/$tarball" | sha256sum -c - >/dev/null 2>&1; then
      info "sha256 verified for $tarball"
    else
      warn "sha256 mismatch for $tarball; refusing to install"
      return 1
    fi
  else
    warn "no checksum retrievable for $tarball; installing unverified"
    note "Go toolchain installed without checksum verification (go.dev unreachable)"
  fi

  run "${SUDO[@]}" rm -rf -- "$GO_ROOT"
  run "${SUDO[@]}" mkdir -p -- "$GO_ROOT"
  run "${SUDO[@]}" tar -xzf "$TMP_DIR/$tarball" -C "$GO_ROOT" --strip-components=1
  run "${SUDO[@]}" ln -sfn -- "$GO_ROOT/bin/go" /usr/local/bin/go
  run "${SUDO[@]}" ln -sfn -- "$GO_ROOT/bin/gofmt" /usr/local/bin/gofmt
  info "Go $want installed in $GO_ROOT"
  ((DRY_RUN)) || FALLBACKS+=("go $want")
}

wire_go_env() {
  local profile=/etc/profile.d/90-go.sh
  cat >"$TMP_DIR/90-go.sh" <<EOF
# Added by the dotfiles installer: Go toolchain and GOPATH binaries.
export PATH="\$PATH:$GO_ROOT/bin:\$HOME/go/bin"
export GOPATH="\${GOPATH:-\$HOME/go}"
export GOBIN="\${GOBIN:-\$HOME/go/bin}"
EOF
  run "${SUDO[@]}" install -m 0644 -- "$TMP_DIR/90-go.sh" "$profile"
  info "wrote $profile (bash/zsh login shells)"

  # Fish ignores /etc/profile.d, so use universal variables instead.
  if ((DRY_RUN)); then
    printf '    [dry-run] fish: set -Ua fish_user_paths %s "$HOME/go/bin"\n' "$GO_ROOT/bin"
  elif have fish; then
    fish -c "contains '$GO_ROOT/bin' \$fish_user_paths; or set -Ua fish_user_paths '$GO_ROOT/bin'"
    fish -c "contains \"\$HOME/go/bin\" \$fish_user_paths; or set -Ua fish_user_paths \"\$HOME/go/bin\""
    fish -c "set -Ux GOPATH \"\$HOME/go\""
    info "added the Go paths to fish universal variables"
  else
    warn "fish is not installed; skipping the fish_user_paths entries"
  fi

  # Graphical sessions started by a display manager do not read profile.d.
  run mkdir -p -- "$USER_HOME/.config/environment.d"
  cat >"$TMP_DIR/90-go.conf" <<EOF
# Added by the dotfiles installer. PATH for GUI sessions is normally inherited
# from the login shell; if your launcher does not find go, add $GO_ROOT/bin and
# $USER_HOME/go/bin to PATH here (environment.d replaces PATH outright).
GOPATH=$USER_HOME/go
GOBIN=$USER_HOME/go/bin
EOF
  run install -m 0644 -- "$TMP_DIR/90-go.conf" "$USER_HOME/.config/environment.d/90-go.conf"
  info "wrote ~/.config/environment.d/90-go.conf (GUI sessions)"
}

install_go_packages() { # <list file>
  local file=$1 line spec mod flag out
  [[ -f $file ]] || {
    warn "$file not found; no Go packages installed"
    return 0
  }
  export PATH="$PATH:$GO_ROOT/bin:$USER_HOME/go/bin"
  export GOPATH="${GOPATH:-$USER_HOME/go}"
  export GOBIN="${GOBIN:-$GOPATH/bin}"
  run mkdir -p -- "$GOBIN"
  info "installing Go packages from $(basename -- "$file")"
  while IFS= read -r line || [[ -n $line ]]; do
    line="${line%%#*}"
    line="$(printf '%s' "$line" | tr -s '[:space:]' ' ')"
    line="${line# }"
    line="${line% }"
    [[ -n $line ]] || continue
    flag=optional
    case "$line" in
      required\ *)
        flag=required
        line="${line#required }"
        ;;
      optional\ *)
        flag=optional
        line="${line#optional }"
        ;;
    esac
    spec="$line"
    mod="${spec%@*}"
    if [[ $spec != *"@"* ]]; then
      warn "  $spec has no @version; refusing to guess (append @latest)"
      mark_missing "go: $spec (missing version)"
      continue
    fi
    if ((DRY_RUN)); then
      printf '    [dry-run] go install %s (%s)\n' "$spec" "$flag"
      continue
    fi
    if out="$(go install "$spec" 2>&1)"; then
      info "  ok      $spec -> ${mod##*/}"
    elif [[ $flag == required ]]; then
      FAILED_REQ+=("$spec")
      printf 'go install %s\n%s\n\n' "$spec" "$out" >>"$TMP_DIR/go-errors.log"
      warn "  FAILED    $spec (required)"
    else
      printf 'go install %s\n%s\n\n' "$spec" "$out" >>"$TMP_DIR/go-errors.log"
      warn "  failed    $spec (optional, skipped)"
    fi
  done <"$file"
  if ! ((DRY_RUN)) && [[ -d $GOBIN ]]; then
    info "Go binaries in $GOBIN: $(find "$GOBIN" -maxdepth 1 -type f -printf '%f ' 2>/dev/null)"
  fi
}

if ((SKIP_GO)); then
  step "Skipping Go (--skip-go)"
else
  step "Installing the Go toolchain"
  if install_go; then
    wire_go_env
  else
    warn "the Go toolchain was not installed"
    note "Go: fetch it from https://go.dev/dl/ and re-run ./install.sh --skip-docker"
  fi
  if have go || [[ -x "$GO_ROOT/bin/go" ]]; then
    step "Installing Go packages from go-packages.txt"
    install_go_packages "$GO_PKG_FILE"
  else
    warn "no Go toolchain available; skipping $(basename -- "$GO_PKG_FILE")"
  fi
fi

# ---------------------------------------------------------------- 11. caches
step "Refreshing font and icon caches"
if have fc-cache; then
  if ((DRY_RUN)); then
    printf '    [dry-run] fc-cache -f\n'
  else
    if fc-cache -f >/dev/null 2>&1; then
      info "fontconfig cache rebuilt"
    else
      warn "fc-cache failed"
    fi
  fi
fi
if have gtk-update-icon-cache; then
  run bash -c 'for d in /usr/share/icons/*/; do gtk-update-icon-cache -q -t -f "$d" 2>/dev/null || true; done'
  info "GTK icon caches refreshed"
elif have update-icon-caches; then
  run bash -c 'update-icon-caches /usr/share/icons/* 2>/dev/null || true'
  info "GTK icon caches refreshed"
else
  info "no icon-cache helper found; icon themes refresh on next login"
fi
if have glib-compile-schemas; then
  run bash -c 'glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null || true'
fi

# ---------------------------------------------------------------- 12. backup
step "Backing up existing configs"
BACKUP_DIR=""
backed_up=0

is_repo_path() { # <path>
  local path=$1 resolved
  resolved="$(readlink -f -- "$path" 2>/dev/null || true)"
  [[ -n $resolved && ($resolved == "$REPO_DIR" || $resolved == "$REPO_DIR"/*) ]]
}

# A real directory holding only links into this checkout is already managed by
# Stow; do not move it or create a fresh backup on every rerun.
has_only_repo_links() {
  local dir=$1 entry resolved
  [[ -d $dir && ! -L $dir ]] || return 1
  while IFS= read -r -d '' entry; do
    [[ -d $entry && ! -L $entry ]] && continue
    resolved="$(readlink -f -- "$entry" 2>/dev/null || true)"
    [[ -n $resolved && ($resolved == "$REPO_DIR" || $resolved == "$REPO_DIR"/*) ]] || return 1
  done < <(find "$dir" -mindepth 1 -print0)
  return 0
}

make_backup_dir() {
  if [[ -z $BACKUP_DIR ]]; then
    local stamp base candidate n
    stamp="$(date +%Y%m%d_%H%M%S)"
    base="$HOME/.dotfiles_backup_$stamp"
    candidate=$base
    n=0
    # Avoid merging with an earlier backup if two runs share a timestamp.
    while [[ -e $candidate ]]; do
      n=$((n + 1))
      candidate="${base}_$n"
    done
    mkdir -p -- "$candidate"
    BACKUP_DIR=$candidate
  fi
}

display_path() {
  local path=$1
  if [[ $path == "$HOME"/* ]]; then
    printf '%s/%s' '~' "${path#"$HOME"/}"
  else
    printf '%s' "$path"
  fi
}

# Stow links every top-level entry of .config, so each one is checked - not just
# nvim/kitty/fastfetch - whenever a foreign file or directory sits in the way.
while IFS= read -r -d '' src; do
  rel=".config/$(basename -- "$src")"
  target="$HOME/$rel"
  [[ -e $target || -L $target ]] || continue
  is_repo_path "$target" && continue
  has_only_repo_links "$target" && continue
  make_backup_dir
  mkdir -p -- "$BACKUP_DIR/$(dirname -- "$rel")"
  run mv -- "$target" "$BACKUP_DIR/$rel"
  info "$rel -> $(display_path "$BACKUP_DIR")/$rel"
  backed_up=1
done < <(find "$REPO_DIR/.config" -mindepth 1 -maxdepth 1 -print0)

if ((backed_up)); then
  info "backup saved in $(display_path "$BACKUP_DIR")"
else
  info "nothing to back up"
fi

# ---------------------------------------------------------------- 13. stow
step "Linking configs with stow"
if ! have stow; then
  # install_pkgs above should have provided it; on a dry run nothing was installed.
  if ((DRY_RUN)); then
    warn "stow is not installed, so the link step was skipped (it runs after 'apt/dnf install stow')"
  else
    die "stow is missing even after package installation; install it manually (apt install stow / dnf install stow)"
  fi
elif ((DRY_RUN)); then
  # Stow spells "do not touch the filesystem" --simulate / --noop, not --dry-run.
  (cd "$REPO_DIR" && stow --restow --simulate . --target="$HOME")
  info "dry run: nothing linked (stow --simulate output above)"
else
  # The explicit target keeps this correct even when the checkout is not
  # directly beneath $HOME; the package operation is stow --restow . from root.
  (cd "$REPO_DIR" && stow --restow . --target="$HOME")
  info "stowed $REPO_DIR -> $HOME"
fi

# ---------------------------------------------------------------- summary
printf '\n%s✓%s %s%s%s dotfiles installed on %s\n' "$GREEN" "$RESET" "$BOLD" "$PKG" "$RESET" "$PRETTY"

if [[ -s "$TMP_DIR/missing.txt" ]]; then
  printf '\n  %sNot provided by the %s repositories:%s\n' "$YELLOW" "$PKG" "$RESET"
  sort -u "$TMP_DIR/missing.txt" | sed 's/^/    - /'
fi
if ((${#FALLBACKS[@]})); then
  printf '  %sInstalled from upstream instead:%s %s\n' "$YELLOW" "$RESET" "${FALLBACKS[*]}"
fi

printf '\n  Next steps\n'
printf '    * Log out and back in so group and PATH changes take effect.\n'
printf '    * Sway session: pick "Sway" at the login screen, or run `sway` from a TTY.\n'
printf '      NVIDIA users: see the README before logging in (wlr-render bits / modesetting).\n'
printf '    * To make Fish your default login shell, run this yourself:\n'
printf '        chsh -s "$(which fish)"\n'
printf '      This script does not create or manage any Fish configuration.\n'
printf '    * Authenticate the GitHub CLI and set your Git identity:\n'
printf '        gh auth login\n'
printf '        git config --global user.name "Your Name"\n'
printf '        git config --global user.email "you@example.com"\n'
printf '    * Install Neovim LSP servers through Mason inside nvim (:Mason).\n'
if ((backed_up)); then
  printf '    * Your old configs are in %s\n' "$(display_path "$BACKUP_DIR")"
fi
if ((${#NOTES[@]})); then
  printf '\n  %sManual follow-ups%s\n' "$YELLOW" "$RESET"
  for n in "${NOTES[@]}"; do
    printf '    - %s\n' "$n"
  done
fi
if [[ -s "$TMP_DIR/go-errors.log" ]]; then
  printf '\n  %sGo module failures (optional ones are harmless):%s\n' "$YELLOW" "$RESET"
  grep '^go install' "$TMP_DIR/go-errors.log" | sed 's/^/    - /'
fi
if ((${#FAILED_REQ[@]})); then
  printf '\n  %sRequired Go modules failed:%s\n' "$RED" "$RESET"
  printf '    - %s\n' "${FAILED_REQ[@]}"
  exit 1
fi
exit 0
