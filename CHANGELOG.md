# Changelog

Port of this repository from a Fedora-only installer to **Fedora + Ubuntu LTS**,
with a Go toolchain, documentation repairs and fixes to scripts that were silently
broken on *both* distros.

## Installer: Ubuntu support (`install.sh`)

The script was rewritten around a package-manager abstraction. Fedora behaviour is
preserved; everything below is new or changed.

| Area | Fedora (before) | Now (Fedora / Ubuntu) |
| --- | --- | --- |
| Distro gate | `grep '^ID=fedora' /etc/os-release` → hard fail on Ubuntu | Reads `/etc/os-release`, maps `ID`/`ID_LIKE` to `dnf` or `apt`; unknown distros still refused. Debian uses the apt path with a warning. |
| Package install | `dnf install -y …` | `install_pkgs()` resolves a canonical name to a distro package (`fd`→`fd-find`, `xz`→`xz-utils`, `fontawesome`→`fonts-font-awesome`, `networkmanager`→`network-manager`, `notify`→`libnotify-bin`, `pactl`→`pulseaudio-utils`, …), checks availability first, and reports what the archive does not carry instead of aborting. |
| Repo bootstrap | none | `apt-get update`, enables `universe` when absent (deb822 and legacy sources are both detected), installs `software-properties-common`, `gnupg`, `ca-certificates`. Fedora keeps `dnf-plugins-core`. |
| Dry run | not supported | `--dry-run` wraps every mutating call in `run()`; nothing is written, and `stow --simulate` previews the links. |
| Idempotency | partly | Every step re-checks state: repo files, GPG keys, group membership, fonts (`fc-list`), Go version, stow links. |

### Fedora-specific items replaced for Ubuntu

1. **`dnf` → `apt`** as the package layer, with `DEBIAN_FRONTEND=noninteractive`.
2. **COPR `atim/lazygit` → upstream GitHub tarball.** Ubuntu has no COPR, and
   lazygit is not in `universe`, so it is installed to `/usr/local/bin` (with an
   apt version check first).
3. **Docker repo `download.docker.com/linux/fedora` → `.../linux/ubuntu`.**
   Ubuntu needs the key at `/etc/apt/keyrings/docker.gpg` (dearmored) plus
   `docker.list` keyed to `$VERSION_CODENAME`, not a `.repo` file.
4. **`rpm -q lazygit` → `dpkg-query`/`apt-cache policy`** availability probes.
5. **`dnf config-manager --add-repo`** kept only on the dnf branch.
6. **Sway `layered-include`.** `.config/sway/config` called
   `/usr/libexec/sway/layered-include`, which only Fedora's sway ships; on Ubuntu the
   include resolves to nothing and sway logs "Unable to open file". It now calls
   `.config/sway/scripts/system-include.sh`, which uses the helper when present and
   otherwise includes only drop-in directories that actually exist.
7. **`/usr/bin/fd`** — Ubuntu's `fd-find` package may install the binary as
   `fd-find`; the installer links `~/.local/bin/fd` in that case.

### Fallbacks for tools the Ubuntu archive ships too old (or not at all)

Version-gated (`ensure_version`): if the archive copy already satisfies the minimum,
nothing is downloaded. Skipped by `--skip-fallback`; each fallback is listed in the
final summary.

| Tool | Minimum | Source used when insufficient |
| --- | --- | --- |
| Neovim | 0.10 (`NVIM_MIN_VERSION`) | GitHub release tarball → `/opt/nvim` + `/usr/local/bin/nvim` |
| lazygit | 0.40 | GitHub release tarball → `/usr/local/bin` |
| yazi | 0.3 | upstream `.deb` (apt) / `.zip` → `/usr/local/bin` (dnf) |
| fastfetch | 2.0 | upstream `fastfetch-linux-<arch>.deb` (Ubuntu < 25.04 does not package it) |
| ghostty | 1.0 | `ppa:mkasberg/ghostty-ubuntu` after an explicit prompt (Ubuntu ≥ 26.04 has it in the archive; 24.04 tops out at 1.3.1 because 1.4 needs GTK 4.18) |
| cliphist | 0.6 | GitHub release binary → `/usr/local/bin` |
| Hack + JetBrainsMono Nerd Fonts | — | `ryanoasis/nerd-fonts` release zips → `~/.local/share/fonts/nerd-fonts` |
| Go | 1.24 (`GO_MIN_VERSION`) | official tarball → `/usr/local/go` |

### New installation steps

* **Wayland/Sway package group** — sway, swaylock, swayidle, swaybg, waybar, rofi,
  dunst, wl-clipboard, grim, slurp, brightnessctl, pamixer, pipewire,
  pipewire-pulse, wireplumber, autotiling, cliphist, yad, mpd/mpc, pavucontrol,
  thunar, wtype, playerctl, wlogout, NetworkManager (+ applet), iio-sensor-proxy,
  cava, wlsunset, libnotify, xdg-utils, xdg-user-dirs, fontconfig, icon themes.
* **User groups** — `video`, `input`, `render` added when the group exists (a missing
  group is skipped, not fatal) with a "log out and back in" note.
* **Font and icon caches** — `fc-cache -f`, `gtk-update-icon-cache` /
  `update-icon-caches`, `glib-compile-schemas`.
* **Brave browser** — opt-in `--with-brave` (third-party apt repo or dnf rpm), since
  the Sway autostart and `Super+O` expect a browser.
* **Backup scope widened** — previously only `.config/nvim`, `.config/kitty` and
  `.config/fastfetch` were backed up. Stow links *every* top-level entry of
  `.config`, so the loop now iterates all of them (sway, waybar, rofi, dunst, yazi,
  tmux, …). Foreign files can no longer make `stow --restow` fail mid-run.

## Go toolchain and packages (new)

* `install_go()` — skips when an existing Go ≥ `GO_MIN_VERSION` is found; otherwise
  resolves the release from `go.dev/VERSION?m=text` (overridable with `GO_VERSION`,
  falling back to the pinned `1.27.5` when the network is unavailable), verifies
  **sha256** (`<file>.sha256`, else `go.dev/dl/?mode=json`), refuses the install on a
  mismatch, and extracts to `/usr/local/go` with `go`/`gofmt` symlinked to
  `/usr/local/bin`.
* `wire_go_env()` — `GOPATH=~/go` and `~/go/bin` on PATH via `/etc/profile.d/90-go.sh`
  (bash/zsh), fish universal variables (fish ignores profile.d) and
  `~/.config/environment.d/90-go.conf` (graphical sessions).
* `install_go_packages()` + **`go-packages.txt`** — declarative list, one
  `module@version` per line, optional `required`/`optional` prefix (default optional),
  comments supported. A spec without `@version` is rejected rather than guessed.
  Required failures exit non-zero; optional failures are collected, reported in the
  summary and written to a log. Pinned versions verified against upstream tags on
  2026-12-29: gopls v0.25.0, shfmt v3.15.0, gofumpt v0.12.0, golangci-lint v2.16.0,
  gosec v2.31.0, air v1.68.0, sesh v2.39.0, gum v2.0.2, mods v1.8.1.

## Documentation fixes

* **Renamed `Firs Aid Help for my dummy and lazy friend.md` →
  `First Aid Help for my dummy and lazy friend.md`** (typo `Firs`). The old name is
  kept as a small redirect stub so existing links keep working; both names are
  excluded from Stow.
* **README rewritten.** It previously claimed Fedora-only support and told readers to
  clone `https://github.com/CodeOpsHQ/dotfiles` — the wrong repository. Now documents:
  supported OS matrix, prerequisites (including the Ubuntu **NVIDIA / sway
  `--unsupported-gpu`** caveat), every installer flag, what runs in each step, the
  fallback table, the Go setup, Stow usage (`--restow`, `--delete`, `--simulate`),
  post-install steps, and a troubleshooting section.
* **First Aid guide updated**: intro now says Fedora *and* Ubuntu; the
  `dnf-plugins-core` row became `dnf-plugins-core` / `software-properties-common`
  (COPR vs PPA/`universe`); the SELinux note gained the Ubuntu AppArmor equivalent
  (no `:z`/`:Z` needed); the backup description matches the widened scope; new
  sections **4.8 Go toolchain** and **4.9 Sway, Waybar and the update widget**, plus
  seven new emergency-cheat-sheet rows (distro detection, `universe`, Nerd Fonts,
  Go PATH, waybar log, sway validation).
* **`.stow-local-ignore` audited and expanded.** A local ignore file *replaces*
  Stow's built-in list, so the defaults are restated and the new repository-only
  paths are added: `CHANGELOG.md`, `go-packages.txt`, `tools/`, `vendor/`, the
  renamed guide, plus editor/OS junk (`.swp`, `.DS_Store`, `.vscode`, `.idea`).
  Verified with `stow --restow --simulate`: **only `.config` is linked into `$HOME`**.
* **`bootstrap.sh`** comment corrected ("Fedora installer" → distro-neutral pointer).

## Waybar: `waybar` vs `waybar_1`

* `waybar_1` is an **alternate/legacy profile**, not a generated copy: it drops
  `custom/notifications`, adds four `mpd` modules, and uses a different surface
  colour (`#24273a` vs `#1a1b26`). Nothing in the Sway config referenced it, and
  `waybar/` is the live profile. Both are documented in the README with instructions
  for switching (`waybar -c … -s …`, or linking `waybar_1` over `waybar`).
* **Fixed a real defect:** `waybar_1/config` and `config-background` included
  `~/.config/waybar/modules.json` — the *other* profile's module file — so the two
  profiles could not diverge. They now include their own `modules*.json`.
* `scripts/swap.sh` was hard-coded to `~/.config/waybar`, so running the
  `waybar_1` copy swapped the wrong profile's files. It now resolves its profile
  from the invocation path, validates that all four files exist before moving
  anything, and restarts waybar unconditionally (the old
  `pkill -x waybar && swaymsg reload` did nothing when waybar was not running).

## Scripts that were broken on Fedora *and* Ubuntu

| File | Problem | Fix |
| --- | --- | --- |
| `.config/waybar{,_1}/scripts/check_updates.sh` | Called `checkupdates` (Arch's `pacman-contrib`); always printed `0`/an error | Detects `apt` (`apt-get -s upgrade`, lock-safe), `dnf` (`dnf -q check-update`) or `pacman`, adds Flatpak updates, prints count + tooltip |
| `.config/waybar{,_1}/modules{,-background}.json` | `custom/pacman` ran `checkupdates` and `on-click: ghostty -e sudo pacman -Syu` | Module renamed `custom/updates`, `exec` → `check_updates.sh`, `on-click` → `update_now.sh`, `exec-if` guards unknown distros |
| `.config/waybar{,_1}/style{,-background}.css` | `#custom-pacman` selector orphaned by the rename | `#custom-updates` |
| `.config/waybar{,_1}/scripts/update_now.sh` | did not exist | New: runs the right updater (`apt full-upgrade` / `dnf upgrade --refresh` / `pacman -Syu`) plus flatpak, in the terminal waybar opens |
| `.config/sway/scripts/clamshell.sh` | Read `/proc/acpi/button/lid/LID/state` (real kernels say `LID0`) and ran `swaymsg output <eDP-1> enable` — a literal `<…>` placeholder, i.e. invalid syntax | Discovers the lid sysfs entry and the internal `eDP-*`/`LVDS-*` output name at runtime; exits quietly when absent |
| `.config/sway/scripts/auto-rotate.sh` | Called `sway-output` (that is sway's *man page*, not a command) and waited forever on `/usr/bin/iio-sensor-proxy` (installed under `/usr/libexec` on both distros) | Uses `swaymsg output <name> rotate …`, polls the `net.hadess.SensorProxy` D-Bus name, gives up after ~5 minutes, only acts on orientation changes |
| `.config/sway/scripts/background-swap.sh` | Final `sed` targeted `$HOME/.config/hypr/scripts/startup` — a Hyprland path that does not exist here, so the choice never persisted and every keypress printed a sed error; also `grep -oP` scraping of the main config and `killall swaybg` | Persists the path in `$XDG_STATE_HOME/sway/background-path` (outside the stowed tree so the checkout stays clean), applies with `swaymsg output * bg … fill`, enumerates supported image types, keeps a tilde-free state file |
| `.config/sway/scripts/light.sh` | Queried `https://freegeoip.app` (retired service) and interpolated unquoted, still-JSON-quoted `jq` output into `wlsunset -l "39.1"` | Tries geojs → ipwho.is → ipinfo.io, parses with `jq` when available, validates the numbers, falls back to fixed coordinates, exits quietly without `wlsunset`, skips when already running |
| `.config/waybar/scripts/Cava.sh` | Referenced `~/.config/cava/config1`, which the repository never contained, so cava ran in its default ncurses mode and the bar module rendered garbage; `killall cava` ran unconditionally; broke when cava was not installed | Ships `.config/cava/config1` (raw ASCII mode, `ascii_max_range = 7`), guards on `command -v cava`, uses `pkill`, keeps the glyph pipeline |
| `.config/waybar/scripts/keyhint.sh` | Title and rows described **Garuda** Sway-WM (`yad … "Garuda Sway-WM keybindings"`, `wofi`, `termite`, `nwggrid`) — none of which this config uses; also relied on `column`/`yad` being present | Rebuilt from the actual bindings in `config.d/default-options-and-keymaps.conf` (ghostty + rofi scripts + cliphist/wtype + Mod+F1 lock); falls back to `dmenu`, then `notify-send`, then stdout when `yad` is absent |
| `.config/sway/config.d/autostart-applications.conf` | **Nothing started waybar**, so the bar never appeared on a fresh install; `exec brave-browser` and `exec ghostty` failed silently when those optional packages were missing; `swap.sh`'s `pkill` then removed the bar permanently | `exec_always ~/.config/waybar/scripts/start-waybar.sh` (idempotent, logs to `$XDG_STATE_HOME/waybar.log`); apps launch through `launch-browser.sh` (native Brave → Flatpak Brave → Firefox → Chromium) and `launch-terminal.sh` (ghostty → kitty → foot → alacritty …); clipboard/autotiling wrapped in `run-if-present.sh` |
| `.config/sway/config.d/default-options-and-keymaps.conf` | `Super+O` hard-coded `flatpak run com.brave.Browser`, contradicting the apt/dnf browser path | Binds `launch-browser.sh` |

## Repository hygiene

* `.config/nvim/img/ascii-image-converter` (9.3 MB prebuilt x86-64 ELF, referenced by
  nothing) moved out of the stowed tree to `vendor/ascii-image-converter`, which
  `.stow-local-ignore` excludes. The 193 KB `logo.jpg` stays.

## Verification performed

* **`tools/lint.sh`** (new) runs the whole gate in one pass and exits non-zero on any
  finding; it currently reports `PASS: repository verification clean`.
* `shellcheck -S warning` over **all 26** `.sh` files in the repo: **26 pass / 0
  fail**. The scripts this port authored are also clean at the stricter
  `-S style` level.
* `shfmt -l -i 2 -ci`: the **22** files the port owns or rewrote are formatted
  (2-space indent, `case` indented). 4 pre-existing scripts —
  `.config/rofi/{launchers/launcher,notifications/notifications,powermenu/powermenu}.sh`
  and `.config/sway/scripts/lockman.sh` — were left untouched on purpose:
  reformatting them produced ~350 lines of whitespace-only diff for zero behaviour
  change, so they are exempted from the shfmt gate instead (and stay shellcheck-clean).
* `bash -n` on every script.
* GNU Stow 2.9 (run from source, since the sandbox had no package) with
  `--restow --simulate` into a scratch target: **only `.config` is linked** — no
  docs, scripts, `tools/`, `vendor/` or git metadata. Verified both by simulation and
  by an actual stow into a throwaway directory.
* Discovered while verifying: Stow spells "no filesystem changes" `--simulate` /
  `--noop` (**not** `--dry-run`, which aborts with `Unknown option: dry-run`), and it
  writes its plan to **stderr**. `install.sh` used `--dry-run`; both facts are now
  reflected in `install.sh` and `tools/lint.sh`.
* `tools/check_jsonc.py` (new) parses the JSONC Waybar configs, which plain `jq`
  cannot: all 8 files in both profiles parse, and `custom/updates` is present.
* `install.sh --dry-run` exercised end-to-end on a Debian/apt sandbox: OS detection,
  apt path, missing-package reporting, universe handling, group membership, backup
  scan and the stow skip all behave as intended. `--help` output verified.
* The Go-package parser was tested against a stub `go` binary: comments, indented
  comments, default-`optional`, explicit `required`/`optional`, missing-`@version`
  rejection, success/failure reporting, `FAILED_REQ` population and the error log.
* `ensure_version` / `ver_ge` / `extract_version` tested against real `--version`
  banners: `NVIM v0.9.5` → 0.9.5 < 0.10.0 (fallback triggers), lazygit's
  `commit=…, build date: 2026-01-01@10:00:00, version: 0.69.0` → 0.69.0, plus
  `26.04`/`22.04` and `1.27.5`/`1.24.0`.
* `check_updates.sh` was unit-tested against captured `apt-get -s upgrade`,
  `apt list --upgradable`, `dnf -q check-update` and `pacman -Qu` output. Two bugs
  found that way and fixed before committing: the `Inst` line regex assumed an
  index column and a bare `(` that apt does not print (matched nothing), and the dnf
  filter `NF == 3 && $1 ~ /\./` rejected normal package names because *names* rarely
  contain a dot.
* `install_go()` was exercised offline against a fabricated Go tarball with a stubbed
  `curl`/`download`, covering all five branches: **matching sha256** → verified and
  installed (binary runs); **mismatching sha256** → *refuses to install*, exits 1 and
  leaves the target directory untouched; **unreachable go.dev** → installs the pinned
  fallback with an explicit warning and a follow-up note; **existing Go ≥ minimum** →
  skips entirely; **existing Go 1.22 < 1.24** → detects it and upgrades in place.
* `dl.google.com`, `go.dev` and `download.docker.com` are not reachable from this
  sandbox, so those three downloads could only be verified through stubs. The
  GitHub-release fallbacks (neovim, lazygit, yazi, fastfetch, cliphist, nerd-fonts)
  were checked against the live GitHub API: current tags are neovim v0.13.0,
  lazygit v0.69.0, yazi 26.9.1, fastfetch 2.73.1, cliphist v0.7.0, and the asset names
  hard-coded in `install.sh` (`nvim-linux-<arch>.tar.gz`,
  `lazygit_<ver>_linux_<arch>.tar.gz`, `yazi-<triple>-unknown-linux-gnu.deb`,
  `fastfetch-linux-<arch>.deb`, `<tag>-linux-<arch>`, `Hack.zip`,
  `JetBrainsMono.zip`) all resolve.
* Every helper script was executed with its target program **absent** (waybar,
  wlsunset, cava, swaymsg, any browser) to confirm it exits quietly with a useful
  message instead of failing on every waybar interval.

## Still manual on Ubuntu

1. **Sway session type.** Install adds the packages; selecting/enabling a Wayland
   session at the display manager is yours (or run `sway` from a TTY). GDM needs
   `WaylandEnable=true` in `/etc/gdm3/custom.conf`.
2. **NVIDIA.** Proprietary drivers are unsupported by wlroots-based compositors
   without work: enable modesetting (`nvidia-drm.modeset=1`) and start
   `sway --unsupported-gpu`. Intel and AMD need nothing extra.
3. **Ghostty on 24.04** requires accepting the community PPA during install
   (version capped at 1.3.1); otherwise use the AppImage or build from source.
4. **Brave** is third-party: `./install.sh --with-brave`, or `--skip` and adjust
   `launch-browser.sh`.
5. **`super+o`/browser and `$term`**: if you use a different terminal, change
   `set $term` in `config.d/default-options-and-keymaps.conf`.
6. **Neovim LSP servers** are fetched by Mason (`:Mason`) on first run; the Go
   language server (`gopls`) is installed by `go-packages.txt`.
7. **Group membership and PATH** for GUI sessions need one logout/login (or
   `systemctl --user restart …` / `newgrp docker`).
8. **`tmux` default-shell** is pinned to `/usr/bin/fish` in `.config/tmux/tmux.conf`;
   change it if you skip Fish.
9. **Wallpapers** (5.5 MB of JPEGs) are committed on purpose; replace them or drop
   `.config/backgrounds` if you do not want them linked.
