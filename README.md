# Dotfiles

Developer configuration for **Fish**, **Ghostty**, **Kitty**, **Neovim**, **tmux**,
**Fastfetch**, **Yazi**, **LazyGit**, **Sway + Waybar + Rofi + Dunst**, **Docker
Engine + Compose**, and a **Go** toolchain with pinned Go tools. Neovim, Kitty and
Ghostty use the **Kanagawa Wave** / **Tokyo Night** palettes; the terminal fonts are
Nerd Fonts (`Hack Nerd Font`, `JetBrainsMono Nerd Font Mono`).

## Supported operating systems

| Distribution | Package backend | Status |
| --- | --- | --- |
| Fedora (current releases) | `dnf` | Supported — original target of this repo |
| Ubuntu 24.04 LTS, 26.04 LTS | `apt` | Supported — `universe` is enabled automatically |
| Debian 12/13 | `apt` | Works through the Ubuntu code path; not exhaustively tested |
| Arch | n/a | The configs are Arch-derived (Garuda), but `install.sh` does not support pacman |

`install.sh` reads `/etc/os-release` and picks `dnf` or `apt` from `ID`/`ID_LIKE`.
Anything else is rejected before a change is made.

## Install

```bash
git clone https://github.com/amirhoseinrafizadeh/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

`bootstrap.sh` is kept as a compatibility wrapper that simply `exec`s `install.sh`.

The script is **idempotent**: re-running it after a `git pull` is the supported way
to update. It installs packages, applies upstream fallbacks for tools the distro
archive ships too old, installs Go and `go-packages.txt`, backs up any foreign
config, and then relinks everything with Stow.

### Options

```
./install.sh [options]

  -n, --dry-run       print the commands instead of running them
  -y, --yes           assume yes for the prompts this script asks
      --skip-docker   do not install or configure Docker Engine
      --skip-go       do not install the Go toolchain or Go packages
      --skip-fonts    do not download Nerd Fonts
      --skip-fallback do not fetch GitHub/PPA fallbacks for missing tools
      --with-brave    also install the Brave browser (third-party apt/dnf repo)
  -h, --help          show this help
```

Environment overrides: `GO_MIN_VERSION` (default `1.24.0`), `GO_VERSION`
(force a specific Go release), `NVIM_MIN_VERSION` (default `0.10.0`),
`GO_INSTALL_DIR`, `GO_PKG_FILE`.

### What it does, in order

1. Detects Fedora or Ubuntu via `/etc/os-release`.
2. Ubuntu only: `apt-get update`, enables `universe`, installs
   `software-properties-common`.
3. Installs the core CLI packages (git, gh, stow, fish, tmux, neovim, kitty,
   fastfetch, fzf, zoxide, ripgrep, fd, bat, jq, htop, python3, nodejs, shellcheck).
4. Installs the Wayland stack the configs need (sway, swaylock/idle/bg, waybar,
   rofi, dunst, wl-clipboard, grim, slurp, brightnessctl, pamixer, pipewire,
   autotiling, cliphist, yad, mpd/mpc, pavucontrol, thunar, wtype, playerctl,
   NetworkManager, cava, wlsunset, icon themes).
5. Replaces tools the distro archive ships too old with upstream builds
   (see [Fallbacks](#fallbacks-for-tools-ubuntu-lts-ships-too-old)).
6. Installs Docker Engine + Compose from the **official distro repository**
   (`download.docker.com/linux/ubuntu` on Ubuntu, `.../linux/fedora` on Fedora)
   and adds your user to the `docker` group.
7. Adds the user to `video` / `input` / `render` when those groups exist.
8. Installs `Hack Nerd Font` and `JetBrainsMono Nerd Font` into
   `~/.local/share/fonts/nerd-fonts`, then refreshes the font and icon caches.
9. Installs Go to `/usr/local/go` and the pinned tools from `go-packages.txt`.
10. Moves any non-Stow config that would be overwritten into
    `~/.dotfiles_backup_<YYYYMMDD_HHMMSS>/`.
11. Runs `stow --restow . --target="$HOME"`.

## Prerequisites

* A 64-bit x86 or ARM machine (`uname -m` must report `x86_64` or `aarch64`).
* A user with `sudo`. Only `sudo` is required; the script never runs as root itself.
* Network access to the distro mirrors, `github.com`, `api.github.com`,
  `download.docker.com`, `dl.google.com` and `go.dev`.
* Wayland: this configuration drives **Sway**. X11-only sessions will start but the
  bar, screenshots and lock screen will not work.

### Ubuntu NVIDIA note

Sway does not support proprietary NVIDIA drivers out of the box. On
Ubuntu with an NVIDIA GPU you need the driver with kernel mode setting enabled and
must launch Sway with `sway --unsupported-gpu`; the installer prints a reminder but
cannot configure the driver for you. Intel/AMD GPUs need no extra steps.

## Fallbacks for tools Ubuntu LTS ships too old (or not at all)

`install.sh` compares the installed version against a minimum and falls back to an
upstream build when it is older or absent. All fallbacks are skipped by
`--skip-fallback`, and every one of them is reported in the final summary.

| Tool | Minimum | Ubuntu 24.04 archive | Fallback used |
| --- | --- | --- | --- |
| Neovim | 0.10 | 0.9.5 | GitHub release tarball → `/opt/nvim`, symlink `/usr/local/bin/nvim` |
| lazygit | 0.40 | not packaged | GitHub release tarball → `/usr/local/bin` |
| yazi | 0.3 | not packaged | upstream `.deb` (apt) / `.zip` (dnf) |
| fastfetch | 2.0 | not packaged before 25.04 | upstream `.deb` from `fastfetch-linux-amd64.deb` |
| ghostty | 1.0 | 26.04+ only | `ppa:mkasberg/ghostty-ubuntu` (asks first) |
| cliphist | 0.6 | not packaged | GitHub release binary → `/usr/local/bin` |
| Hack / JetBrainsMono Nerd Fonts | — | not packaged | `nerd-fonts` release zips → `~/.local/share/fonts` |
| Go toolchain | 1.24 | 1.22 (outdated) | official tarball → `/usr/local/go`, sha256-verified |

On 24.04 the Ghostty PPA tops out at Ghostty 1.3.1 because 1.4+ requires GTK 4.18.
If you decline the PPA, the AppImage or a source build are the alternatives.

## Go

The toolchain goes to `/usr/local/go` with `go`/`gofmt` symlinked into
`/usr/local/bin`. `GOPATH` defaults to `~/go` and `~/go/bin` is added to `PATH` in
three places, because a GUI Sway session does not inherit a login shell's profile:

* `/etc/profile.d/90-go.sh` — bash/zsh
* fish universal variables (`fish_user_paths`, `GOPATH`) — fish
* `~/.config/environment.d/90-go.conf` — systemd user environment for graphical sessions

`go-packages.txt` is the declarative list of Go tools. Each line is
`[required|optional] <module>@<version>`; the version pin is mandatory and the
installer will not substitute `@latest`. Required failures exit non-zero, optional
ones are logged and skipped, so a broken upstream tag cannot wreck the install.

## Stow

Everything under `.config/` is linked into `$HOME` by GNU Stow, and the package is
the repository root:

```bash
cd ~/dotfiles
stow --restow --target="$HOME" .     # relink after a git pull
stow --delete --target="$HOME" .     # unlink (keeps the backup, removes symlinks)
stow --simulate --target="$HOME" .   # preview what would be linked
```

`.stow-local-ignore` keeps repository-only files out of `$HOME`: the two Markdown
guides, `install.sh`, `bootstrap.sh`, `CHANGELOG.md`, `go-packages.txt`, `tools/`,
`vendor/` and the git metadata. Because a local ignore file **replaces** Stow's
built-in list, that file also re-states the defaults (`RCS`, `CVS`, `.git`, …).

## Configuration

| Path | What it is |
| --- | --- |
| `.config/nvim/init.lua` | Neovim: Kanagawa Wave, Telescope, Neo-tree, Treesitter, LSP + Mason |
| `.config/kitty/kitty.conf` | Kanagawa Wave palette, JetBrainsMono Nerd Font Mono, large-paste confirmation |
| `.config/ghostty/config` | Tokyo Night theme, Hack Nerd Font, quick terminal on `ctrl+grave_accent` |
| `.config/tmux/tmux.conf` | tmux using Fish as `default-shell` |
| `.config/fastfetch/config.jsonc` | Fastfetch layout with Hardware / Software / Uptime boxes |
| `.config/yazi/` | Yazi plugins and the tokyonight flavor |
| `.config/lazygit/config.yml` | LazyGit theme |
| `.config/sway/` | Sway: `config` plus modular `config.d/*.conf` drop-ins and `scripts/` |
| `.config/swaylock/` | Lock screen theme (Hack Nerd Font Mono) |
| `.config/dunst/` | Notification daemon: font stack `Fira Sans, Hack Nerd Font, Font Awesome` |
| `.config/rofi/` | Launcher, power menu and a Dunst notification centre |
| `.config/waybar/`, `.config/waybar_1/` | Two status-bar profiles — see below |
| `.config/cava/config1` | Raw-mode visualizer config used by the Waybar cava module |

### waybar vs. waybar_1

Both directories are complete, independent **Waybar profiles**; neither is
generated from the other and Stow links both.

* `waybar/` — the profile you are using. It is what the keybindings and every
  `~/.config/waybar/scripts/*` path in the Sway config reference, and its
  `config` includes `~/.config/waybar/modules.json`.
* `waybar_1/` — an **alternate/legacy profile** kept for comparison. It drops the
  `custom/notifications` module, adds four `mpd` modules to the left side, and uses
  a slightly different colour palette (`#24273a` vs `#1a1b26`). Nothing in the Sway
  config points at it.

Inside either profile, `config`/`style.css` are the active pair and
`config-background`/`style-background.css` are the "wallpaper visible" pair.
`scripts/swap.sh` toggles between those two pairs **for the profile it lives in**
(it resolves the profile from its own path, so `~/.config/waybar_1/scripts/swap.sh`
swaps `waybar_1`, not `waybar`). `Super+Shift+W` runs `waybar/scripts/swap.sh`, and
the `custom/swap` module in the bar does the same.

To switch the compositor to the other profile, point Sway at it — Waybar itself has
no "profile" concept, it just reads `~/.config/waybar/config` unless told otherwise:

```bash
# try the alternate profile
waybar -c ~/.config/waybar_1/config -s ~/.config/waybar_1/style.css

# ...or make it permanent by linking it over the active one
mkdir -p ~/.local/share/waybar-backup
mv ~/.config/waybar/config ~/.config/waybar/style.css ~/.local/share/waybar-backup/
ln -s ~/.config/waybar_1/config          ~/.config/waybar/config
ln -s ~/.config/waybar_1/style.css       ~/.config/waybar/style.css
swaymsg exec pkill -x waybar && waybar &
```

If you adopt `waybar_1` for real, delete `waybar/` from the checkout so the two
profiles cannot drift apart.

## Post-install

```bash
chsh -s "$(which fish)"   # optional: make Fish the login shell
gh auth login
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
```

* Log out and back in once after installing so the `docker`, `video`, `input` and
  `render` group changes take effect. Group membership in `docker` is
  **root-equivalent**; only grant it to users you trust.
* Start Sway by selecting the "Sway" session at the login screen, or `sway` from a
  TTY.
* Inside Neovim run `:Mason` to install the LSP servers and formatters — the repo
  configures the plugins but does not vendor the language binaries.
* Fish is installed as a package only; this repository intentionally ships no Fish
  configuration.
* `~/.config/backgrounds/` holds 31 JPEGs so that the wallpaper keybinding works out
  of the box. They are committed on purpose; replace them with your own and commit,
  or delete the directory and set your own `output * bg` line.

## Troubleshooting

**`E: Unable to locate package fastfetch` / `ghostty`** — expected. Ubuntu carries
`fastfetch` from 25.04 and `ghostty` from 26.04; the installer uses the upstream
`.deb` and the community PPA respectively. Re-run without `--skip-fallback`.

**Terminal shows boxes instead of icons** — the Nerd Fonts were not installed
(`--skip-fonts`, or no network). Re-run the installer, then `fc-cache -f`. Verify
with `fc-list | grep -i "nerd"`.

**`sway: could not find any output`** — no modesetting/KMS for your GPU. On Intel/AMD
make sure `i915`/`amdgpu` is loaded; on NVIDIA use `sway --unsupported-gpu` with KMS
enabled.

**Waybar shows nothing, or a `custom/updates` error** — the update module runs
`~/.config/waybar/scripts/check_updates.sh`, which auto-detects `apt`, `dnf` or
`pacman`. The old script called `checkupdates`, which only exists on Arch. Test it
directly: `~/.config/waybar/scripts/check_updates.sh | head -1`.

**Screenshots / clipboard do nothing** — `grim`, `slurp`, `wl-clipboard` and
`cliphist` come from the Wayland package group; confirm with
`command -v grim slurp wl-copy cliphist`.

**Neovim is the distro version, not the fallback** — the fallback writes
`/usr/local/bin/nvim`. `/usr/bin` precedes `/usr/local/bin` in some images; check
`command -v nvim` and `update-alternatives --display nvim` if it looks wrong.

**Go tools installed but `command not found`** — you are in a shell started before the
install. Source `/etc/profile.d/90-go.sh`, restart fish, or log out and back in for
graphical sessions.

**Old configs disappeared** — everything that stood in the way of a link was moved to
`~/.dotfiles_backup_<timestamp>/` before Stow ran; copy it back and re-run
`stow --restow`.

## Verifying changes

```bash
tools/lint.sh          # everything below, in one pass
tools/lint.sh --format # also rewrite the shell scripts this repo owns
```

Run by hand, the checks are:

```bash
shellcheck -S warning $(find . -name '*.sh')   # 26 files, all clean
shfmt -l -i 2 -ci install.sh bootstrap.sh      # no output means formatted
python3 tools/check_jsonc.py .config/waybar/config .config/waybar/modules.json
stow --restow --simulate --target="$HOME" .    # review what would link
```

* `tools/check_jsonc.py` validates the Waybar configs, which are JSON *with
  comments* (JSONC) and therefore not parseable by plain `jq`.
* `tools/lint.sh` also asserts that a simulated stow run links **only** `.config`
  into `$HOME`. Note that Stow writes its plan to **stderr**, so capture `2>&1`
  when parsing `stow --simulate` output.
* Four legacy scripts (`.config/rofi/*.sh`, `.config/sway/scripts/lockman.sh`)
  keep their original indentation; they pass `shellcheck` and are only exempt from
  the `shfmt` gate, so the port does not bury real changes in whitespace churn.
* `stow` spells "no filesystem changes" as `--simulate` / `--noop`, **not**
  `--dry-run` (which makes stow exit with `Unknown option`).

## Documentation

The bilingual Persian/English cheat sheet lives in
[First Aid Help for my dummy and lazy friend.md](<First%20Aid%20Help%20for%20my%20dummy%20and%20lazy%20friend.md>).
The file was previously named `Firs Aid Help for my dummy and lazy friend.md`; that
name is now a redirect stub, and neither file is linked into `$HOME`.

## License

MIT; see [LICENSE](LICENSE).
