#!/usr/bin/env bash
#
# autosetup: configure a fresh Debian machine for development.
# Run as root. Safe to run more than once. See README.md.
#
# Usage: setup.sh <user> <github-user> [modern|legacy|experimental]
#   user         existing local user to configure (e.g. paulo)
#   github-user  GitHub account whose public SSH keys may log in (e.g. paulocesar)
#   modern        (default) Neovim with the Lua config in files/nvim
#   legacy        Vim with the vimscript config in files/vim/vimrc, for old servers
#                 whose Neovim is too old for the Lua config
#   experimental  upstream Neovim with modern Lua plugins (files/nvim-experimental),
#                 plus the tree-sitter CLI and lumen
#
set -euo pipefail

TARGET_USER=""   # local user to configure (1st argument)
GITHUB_USER=""   # GitHub account whose public keys may log in over SSH (2nd argument)
# Where the SSH public keys come from; defaults to https://github.com/$GITHUB_USER.keys
# (override, e.g. with a file:// URL, for tests)
AUTHORIZED_KEYS_URL="${AUTHORIZED_KEYS_URL:-}"

PACKAGES=(sudo git zsh tmux tmuxinator curl ca-certificates openssh-server)

MODE="modern"   # set by parse_args: modern (Neovim), legacy (Vim) or experimental

# Experimental mode: pinned upstream releases, checked against these sha256 sums
# (from the GitHub release assets). To upgrade, change the version and both sums.
NVIM_VERSION=v0.13.0
declare -gA NVIM_SHA256=(
  [x86_64]=c5729f72f4e1928b5a986237f6b9e0751471724734389c3d6110dab857a805a0
  [aarch64]=2b7008f7f7dbf794b5d9e9a21422d629b4e46df98954b67eca1e0700c21f98b8
)
TREE_SITTER_VERSION=v0.27.3
declare -gA TREE_SITTER_SHA256=(
  [x86_64]=7e2749220beb2aa6cfdde777b71539bd6dfbbcaf6ad5ecf5c2fe19eeeabb2c6e
  [aarch64]=e6f441fac912f570d5acb20102207d72ed7dd45ce4f14db6396e1a72efbbb1e5
)
LUMEN_VERSION=v2.32.0
declare -gA LUMEN_SHA256=(
  [x86_64]=596ea1dc78f63dd419854206adb2038a04be2248084373602c9a88a4efbf51a1
  [aarch64]=ebdb801b5639a913094dff1820c7b5ace91cedb0832dd027a16abe1d557eea89
)
MACHINE_ARCH="$(uname -m)"   # x86_64 or aarch64 for experimental mode

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES_DIR="$SCRIPT_DIR/files"
TIMESTAMP="$(date +%Y%m%d%H%M%S)"
# System paths (variables so the specs can point them at a sandbox)
SSHD_CONFIG=/etc/ssh/sshd_config
SSHD_DROPIN=/etc/ssh/sshd_config.d/00-autosetup.conf
SSHD_PRIVSEP_DIR=/run/sshd
# Marks the settings block written into sshd_config on OpenSSH < 8.2
SSHD_BLOCK_BEGIN="# BEGIN autosetup (managed by setup.sh: key-only login)"
SSHD_BLOCK_END="# END autosetup"
SUDOERS_DIR=/etc/sudoers.d
OS_RELEASE=/etc/os-release
OPT_DIR=/opt                 # upstream releases go in $OPT_DIR/<name>-<version>
LOCAL_BIN=/usr/local/bin     # ... and are linked from here

# Set by resolve_user
TARGET_HOME=""
TARGET_GROUP=""

# Summary of steps that were skipped or need attention
WARNINGS=()

# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------

log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
warn() { printf '\033[1;33m!!  %s\033[0m\n' "$*" >&2; WARNINGS+=("$*"); }
die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

TMP_FILES=()
cleanup() { [[ ${#TMP_FILES[@]} -gt 0 ]] && rm -f "${TMP_FILES[@]}"; return 0; }
trap cleanup EXIT

# make_tmp VAR: create a temp file (removed on exit) and store its path in VAR.
make_tmp() {
  local f
  f="$(mktemp)"
  TMP_FILES+=("$f")
  printf -v "$1" '%s' "$f"
}

has_systemd() { [[ -d /run/systemd/system ]]; }
is_root() { [[ $EUID -eq 0 ]]; }

# Run a command as the target user, from their home directory. Only root can (and
# needs to) switch users; "setup-vim.sh MODE config" runs as the target user already.
as_user() {
  local switch=()
  is_root && switch=(runuser -u "$TARGET_USER" --)
  (cd "$TARGET_HOME" && ${switch[@]+"${switch[@]}"} env HOME="$TARGET_HOME" USER="$TARGET_USER" "$@")
}

# install_file SRC DEST MODE
# Copy SRC to DEST owned by the target user. Skips if identical; backs up a
# differing DEST as DEST.bak.<timestamp> first. Parent dirs are created as the user.
install_file() {
  local src="$1" dest="$2" mode="$3"
  if [[ -f "$dest" ]] && cmp -s "$src" "$dest"; then
    info "unchanged: $dest"
    return 0
  fi
  as_user mkdir -p "$(dirname "$dest")"
  if [[ -e "$dest" ]]; then
    mv "$dest" "$dest.bak.$TIMESTAMP"
    info "backed up: $dest -> $dest.bak.$TIMESTAMP"
  fi
  install -m "$mode" -o "$TARGET_USER" -g "$TARGET_GROUP" "$src" "$dest"
  info "installed: $dest"
}

# ---------------------------------------------------------------------------
# checks
# ---------------------------------------------------------------------------

usage() {
  cat <<USAGE
Usage: $0 <user> <github-user> [modern|legacy|experimental]

  user          existing local user to configure
  github-user   GitHub account whose public SSH keys may log in
                (https://github.com/<github-user>.keys)
  modern        (default) install Neovim with the Lua config
  legacy        install Vim with the vimscript config (for old servers)
  experimental  install upstream Neovim with modern Lua plugins (LSP,
                treesitter, telescope, ...), the tree-sitter CLI and lumen

Example: $0 paulo paulocesar
USAGE
}

usage_error() { usage >&2; die "$1"; }

parse_args() {
  [[ ${1:-} == -h || ${1:-} == --help ]] && { usage; exit 0; }
  [[ $# -ge 1 ]] || usage_error "missing user"
  [[ $# -ge 2 ]] || usage_error "missing GitHub user"
  [[ $# -le 3 ]] || usage_error "too many arguments"

  TARGET_USER="$1"
  GITHUB_USER="$2"
  # GitHub usernames: letters, digits and single hyphens, not at either end
  [[ $GITHUB_USER =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$ ]] ||
    usage_error "invalid GitHub username: $GITHUB_USER"

  case "${3:-modern}" in
    modern) MODE=modern ;;
    legacy) MODE=legacy ;;
    experimental) MODE=experimental ;;
    *) usage_error "unknown mode: $3" ;;
  esac
}

require_root() {
  [[ $EUID -eq 0 ]] || die "run as root (e.g. 'su -' then run this script, or 'sudo $0')"
}

check_os() {
  if [[ -r "$OS_RELEASE" ]] && grep -q '^ID=debian' "$OS_RELEASE"; then
    return 0
  fi
  warn "this does not look like Debian; continuing anyway"
}

# Experimental mode downloads prebuilt binaries, which exist only for these.
check_arch() {
  case "$MACHINE_ARCH" in
    x86_64 | aarch64) return 0 ;;
    *) die "unsupported architecture: $MACHINE_ARCH (experimental mode needs x86_64 or aarch64)" ;;
  esac
}

resolve_user() {
  local entry
  entry="$(getent passwd "$TARGET_USER")" ||
    die "user '$TARGET_USER' does not exist; create it first (adduser $TARGET_USER)"
  TARGET_HOME="$(cut -d: -f6 <<<"$entry")"
  TARGET_GROUP="$(id -gn "$TARGET_USER")"
  [[ -d "$TARGET_HOME" ]] || die "home directory $TARGET_HOME of '$TARGET_USER' does not exist"
  [[ -d "$FILES_DIR" ]] || die "missing $FILES_DIR; run setup.sh from a full clone of the repository"
}

# ---------------------------------------------------------------------------
# steps
# ---------------------------------------------------------------------------

# The packages the editor of $MODE needs (also used by setup-vim.sh).
editor_packages() {
  case $MODE in
    legacy) echo vim ;;
    # Neovim comes from upstream (install_release_tools); a C compiler builds the
    # treesitter parsers, ripgrep/fd speed up telescope, unzip is used by mason
    experimental) echo build-essential ripgrep fd-find unzip ;;
    *) echo neovim ;;
  esac
}

install_packages() {
  local editor
  read -ra editor <<<"$(editor_packages)"
  PACKAGES+=("${editor[@]}")
  log "Installing packages: ${PACKAGES[*]}"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -y -q "${PACKAGES[@]}"
}

configure_sudo() {
  log "Allowing '$TARGET_USER' to use sudo without a password"
  # sudo ignores files in sudoers.d whose names contain a dot
  local dest="$SUDOERS_DIR/${TARGET_USER//./_}" tmp
  make_tmp tmp
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$TARGET_USER" >"$tmp"
  visudo -cqf "$tmp" || die "generated sudoers rule failed validation"
  if [[ -f "$dest" ]] && cmp -s "$tmp" "$dest"; then
    info "unchanged: $dest"
    return 0
  fi
  install -m 0440 -o root -g root "$tmp" "$dest"
  info "installed: $dest"
}

# Download the GitHub public keys and merge them into authorized_keys.
# Returns non-zero (without changing anything) if no valid key could be fetched.
install_authorized_keys() {
  local url="${AUTHORIZED_KEYS_URL:-https://github.com/$GITHUB_USER.keys}"
  local ssh_dir="$TARGET_HOME/.ssh"
  local ak="$ssh_dir/authorized_keys"
  local fetched merged

  info "fetching public keys from $url"
  make_tmp fetched
  if ! curl -fsSL --retry 3 --connect-timeout 10 "$url" -o "$fetched"; then
    warn "could not download $url"
    return 1
  fi
  if ! grep -q '[^[:space:]]' "$fetched" || ! ssh-keygen -l -f "$fetched" >/dev/null 2>&1; then
    warn "$url has no valid public keys (add one at https://github.com/settings/keys)"
    return 1
  fi
  info "found $(grep -c '[^[:space:]]' "$fetched") key(s) on GitHub"

  # keep existing keys, add new ones; dedupe on the key blob (ignores comments/options)
  make_tmp merged
  local inputs=("$fetched")
  [[ -f "$ak" ]] && inputs=("$ak" "$fetched")
  awk '
      NF == 0 || /^#/ { if (NF) print; next }
      {
        key = $0
        for (i = 1; i < NF; i++)
          if ($i ~ /^(ssh-|ecdsa-|sk-)/) { key = $(i + 1); break }
        if (!seen[key]++) print
      }' "${inputs[@]}" >"$merged"

  install -d -m 0700 -o "$TARGET_USER" -g "$TARGET_GROUP" "$ssh_dir"
  if [[ -f "$ak" ]] && cmp -s "$merged" "$ak"; then
    info "unchanged: $ak"
  else
    install -m 0600 -o "$TARGET_USER" -g "$TARGET_GROUP" "$merged" "$ak"
    info "updated: $ak"
  fi
}

configure_ssh() {
  log "Configuring the SSH server (key-only login)"

  if has_systemd; then
    systemctl enable --now ssh >/dev/null
  else
    warn "systemd is not running; start sshd yourself"
  fi

  if ! install_authorized_keys; then
    warn "SSH hardening skipped: password login is still enabled"
    return 0
  fi

  mkdir -p "$SSHD_PRIVSEP_DIR" "$(dirname "$SSHD_DROPIN")"   # sshd -t needs the privsep dir

  # OpenSSH < 8.7 (Debian <= 11) only knows the old name of this option
  local kbd=KbdInteractiveAuthentication
  if ! sshd -t -o KbdInteractiveAuthentication=no >/dev/null 2>&1; then
    kbd=ChallengeResponseAuthentication
  fi

  local tmp
  make_tmp tmp
  cat >"$tmp" <<SSHD
# Managed by autosetup (setup.sh). Only public-key logins are allowed.
PubkeyAuthentication yes
PasswordAuthentication no
$kbd no
PermitRootLogin prohibit-password
SSHD

  if sshd_supports_include; then
    configure_sshd_dropin "$tmp"
  else
    configure_sshd_block "$tmp"
  fi
}

# True unless sshd rejects "Include" (sshd_config only supports it from OpenSSH 8.2).
sshd_supports_include() {
  local probe out
  make_tmp probe
  printf 'Include %s.d/*.conf\n' "$probe" >"$probe"
  out="$(sshd -t -f "$probe" 2>&1)" || true
  ! grep -qi 'Bad configuration option: Include' <<<"$out"
}

# reload_sshd_and_verify: apply a validated config
reload_sshd_and_verify() {
  if has_systemd; then
    systemctl reload-or-restart ssh
    info "sshd reloaded"
  fi
  verify_sshd_password_off
}

# configure_sshd_dropin SETTINGS_FILE: OpenSSH >= 8.2, settings in sshd_config.d
configure_sshd_dropin() {
  local tmp="$1"

  # Some sshd_config files (e.g. upgraded systems) have no Include for
  # sshd_config.d, so the drop-in would be silently ignored.
  local cfg_backup=""
  if ! grep -Eqi '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/' "$SSHD_CONFIG"; then
    cfg_backup="$SSHD_CONFIG.bak.$TIMESTAMP"
    cp -p "$SSHD_CONFIG" "$cfg_backup"
    { echo "Include /etc/ssh/sshd_config.d/*.conf"; cat "$cfg_backup"; } >"$SSHD_CONFIG"
    info "added 'Include /etc/ssh/sshd_config.d/*.conf' to $SSHD_CONFIG (backup: $cfg_backup)"
  fi

  if [[ -z "$cfg_backup" && -f "$SSHD_DROPIN" ]] && cmp -s "$tmp" "$SSHD_DROPIN"; then
    info "unchanged: $SSHD_DROPIN"
    verify_sshd_password_off
    return 0
  fi

  local dropin_backup=""
  if [[ -f "$SSHD_DROPIN" ]]; then
    make_tmp dropin_backup
    cp -p "$SSHD_DROPIN" "$dropin_backup"
  fi
  install -m 0644 -o root -g root "$tmp" "$SSHD_DROPIN"

  if ! sshd -t; then
    if [[ -n "$dropin_backup" ]]; then cp -p "$dropin_backup" "$SSHD_DROPIN"; else rm -f "$SSHD_DROPIN"; fi
    if [[ -n "$cfg_backup" ]]; then cp -p "$cfg_backup" "$SSHD_CONFIG"; fi
    die "sshd rejected the new configuration; it was rolled back"
  fi
  info "installed: $SSHD_DROPIN"
  reload_sshd_and_verify
}

# configure_sshd_block SETTINGS_FILE: OpenSSH < 8.2 has no Include, so the settings
# go in a marked block at the top of sshd_config (the first value of an option wins).
configure_sshd_block() {
  local tmp="$1" new
  make_tmp new
  {
    echo "$SSHD_BLOCK_BEGIN"
    grep -v '^#' "$tmp"
    echo "$SSHD_BLOCK_END"
    # the rest of sshd_config, without an older managed block
    # (matched by prefix, so blocks with older marker wording are replaced too)
    awk -v b="# BEGIN autosetup" -v e="$SSHD_BLOCK_END" '
      index($0, b) == 1 { skip = 1; next }
      skip && index($0, e) == 1 { skip = 0; next }
      !skip' "$SSHD_CONFIG"
  } >"$new"

  if cmp -s "$new" "$SSHD_CONFIG"; then
    info "unchanged: $SSHD_CONFIG"
    verify_sshd_password_off
    return 0
  fi

  local cfg_backup="$SSHD_CONFIG.bak.$TIMESTAMP"
  cp -p "$SSHD_CONFIG" "$cfg_backup"
  cat "$new" >"$SSHD_CONFIG"   # keeps the file's owner and mode

  if ! sshd -t; then
    cp -p "$cfg_backup" "$SSHD_CONFIG"
    die "sshd rejected the new configuration; it was rolled back"
  fi
  info "updated: $SSHD_CONFIG (settings block on top; backup: $cfg_backup)"
  reload_sshd_and_verify
}

# Check that the effective sshd config really has password login off.
verify_sshd_password_off() {
  if sshd -T 2>/dev/null | grep -qx 'passwordauthentication no'; then
    info "verified: password login is off"
  else
    warn "sshd still allows password login; look for an earlier PasswordAuthentication line in $SSHD_CONFIG or /etc/ssh/sshd_config.d/"
  fi
}

configure_tmux() {
  log "Configuring tmux"
  install_file "$FILES_DIR/tmux/.tmux.conf" "$TARGET_HOME/.tmux.conf" 0644

  local tpm="$TARGET_HOME/.tmux/plugins/tpm"
  if [[ -d "$tpm/.git" ]]; then
    info "TPM already installed"
  else
    as_user git clone -q --depth 1 https://github.com/tmux-plugins/tpm "$tpm"
    info "installed TPM: $tpm"
  fi
}

# install_release NAME VERSION URL SHA256 BIN [STRIP]
# Install a prebuilt upstream release into $OPT_DIR/NAME-VERSION (BIN is the
# executable's path inside it) and link $LOCAL_BIN/NAME to it. URL is a .tar.gz
# (STRIP leading path components are dropped) or a gzipped lone binary (.gz).
# The download is checked against SHA256 and unpacked in a staging dir, so a
# failed or tampered download never leaves a partial install behind.
install_release() {
  local name="$1" version="$2" url="$3" sha="$4" bin="$5" strip="${6:-0}"
  local dest="$OPT_DIR/$name-$version" link="$LOCAL_BIN/$name"

  if [[ -x "$dest/$bin" ]]; then
    info "$name $version already installed"
  else
    local archive staging
    make_tmp archive
    curl -fsSL --retry 3 --connect-timeout 10 -o "$archive" "$url" ||
      die "could not download $name from $url"
    [[ "$(sha256sum "$archive" | cut -d' ' -f1)" == "$sha" ]] ||
      die "checksum mismatch for $name $version ($url); nothing was installed"

    mkdir -p "$OPT_DIR"
    staging="$(mktemp -d "$OPT_DIR/.$name.XXXXXX")"
    case "$url" in
      *.tar.gz) tar -xzf "$archive" -C "$staging" --no-same-owner --strip-components="$strip" ;;
      *.gz) mkdir -p "$(dirname "$staging/$bin")" && gunzip -c "$archive" >"$staging/$bin" ;;
    esac || { rm -rf "$staging"; die "could not unpack $name from $url"; }
    chmod 0755 "$staging" "$staging/$bin" 2>/dev/null ||
      { rm -rf "$staging"; die "$url has no $bin"; }

    rm -rf "$dest"   # an incomplete older attempt
    mv "$staging" "$dest"
    info "installed: $dest"
  fi

  if [[ "$(readlink "$link" 2>/dev/null)" != "$dest/$bin" ]]; then
    mkdir -p "$LOCAL_BIN"
    ln -sfn "$dest/$bin" "$link"
    info "linked: $link -> $dest/$bin"
  fi
}

# Experimental mode: upstream Neovim (Debian's is too old for the current plugins),
# the tree-sitter CLI (nvim-treesitter needs a newer one than Debian's) and lumen.
install_release_tools() {
  log "Installing upstream releases: Neovim $NVIM_VERSION, tree-sitter $TREE_SITTER_VERSION, lumen $LUMEN_VERSION"
  local nvim_arch=x86_64 ts_arch=x64
  [[ $MACHINE_ARCH == aarch64 ]] && { nvim_arch=arm64; ts_arch=arm64; }

  install_release nvim "$NVIM_VERSION" \
    "https://github.com/neovim/neovim/releases/download/$NVIM_VERSION/nvim-linux-$nvim_arch.tar.gz" \
    "${NVIM_SHA256[$MACHINE_ARCH]}" bin/nvim 1
  install_release tree-sitter "$TREE_SITTER_VERSION" \
    "https://github.com/tree-sitter/tree-sitter/releases/download/$TREE_SITTER_VERSION/tree-sitter-linux-$ts_arch.gz" \
    "${TREE_SITTER_SHA256[$MACHINE_ARCH]}" tree-sitter
  install_release lumen "$LUMEN_VERSION" \
    "https://github.com/jnsahaj/lumen/releases/download/$LUMEN_VERSION/lumen-$MACHINE_ARCH-unknown-linux-gnu.tar.gz" \
    "${LUMEN_SHA256[$MACHINE_ARCH]}" lumen
}

# install_nvim_config SRC: install the Lua config tree SRC as ~/.config/nvim.
install_nvim_config() {
  local src="$1" dest="$TARGET_HOME/.config/nvim"

  # nvim refuses to start with both init.vim and init.lua present
  if [[ -f "$dest/init.vim" ]]; then
    mv "$dest/init.vim" "$dest/init.vim.bak.$TIMESTAMP"
    info "backed up old vimscript config: $dest/init.vim.bak.$TIMESTAMP"
  fi

  # modules of the other Neovim mode (e.g. lua/plugins/ale.lua): lazy.nvim imports
  # every lua/plugins/*.lua, so they are moved aside (renamed, no longer .lua)
  local file rel
  while IFS= read -r -d '' file; do
    rel="${file#"$dest"/}"
    if [[ ! -f "$src/$rel" ]]; then
      mv "$file" "$file.bak.$TIMESTAMP"
      info "backed up: $file -> $file.bak.$TIMESTAMP (not part of this mode)"
    fi
  done < <(find "$dest/lua/config" "$dest/lua/plugins" -maxdepth 1 -type f -name '*.lua' -print0 2>/dev/null | sort -z)

  while IFS= read -r -d '' file; do
    rel="${file#"$src"/}"
    install_file "$file" "$dest/$rel" 0644
  done < <(find "$src" -type f -print0 | sort -z)

  as_user mkdir -p "$TARGET_HOME/.tmp"   # swap/undo/backup dir used by the config
}

configure_neovim() {
  log "Configuring Neovim"
  install_nvim_config "$FILES_DIR/nvim"

  info "installing plugins (lazy.nvim)"
  if ! as_user nvim --headless "+Lazy! sync" +qa >/dev/null 2>&1; then
    warn "Neovim plugin install failed; open nvim and run :Lazy sync"
  fi

  set_default_editor /usr/bin/nvim
}

configure_neovim_experimental() {
  log "Configuring Neovim (experimental)"
  local nvim="$LOCAL_BIN/nvim"
  install_nvim_config "$FILES_DIR/nvim-experimental"

  # $LOCAL_BIN first: the upstream nvim, and the tree-sitter CLI that builds parsers
  info "installing plugins (lazy.nvim)"
  if ! as_user env PATH="$LOCAL_BIN:$PATH" "$nvim" --headless "+Lazy! sync" +qa >/dev/null 2>&1; then
    warn "Neovim plugin install failed; open nvim and run :Lazy sync"
  fi
  info "installing treesitter parsers"
  if ! as_user env PATH="$LOCAL_BIN:$PATH" "$nvim" --headless +TSInstallConfigured +qa >/dev/null 2>&1; then
    warn "treesitter parser install failed; open nvim and run :TSInstallConfigured"
  fi

  # Debian's neovim package registers its own nvim; this one must be registered first
  update-alternatives --install /usr/bin/editor editor "$nvim" 40 >/dev/null
  set_default_editor "$nvim"
}

# True if $1 is a complete plug.vim (a cut-off download lacks its last line).
plug_vim_ok() { [[ -f "$1" ]] && tail -n 5 "$1" | grep -q 'unlet s:cpo_save'; }

install_vim_config() {
  install_file "$FILES_DIR/vim/vimrc" "$TARGET_HOME/.vimrc" 0644
  as_user mkdir -p "$TARGET_HOME/.tmp"   # swap/undo/backup dir used by the config
}

configure_vim() {
  log "Configuring Vim (legacy)"
  install_vim_config

  local plug="$TARGET_HOME/.vim/autoload/plug.vim"
  if plug_vim_ok "$plug"; then
    info "vim-plug already installed"
  else
    # download to a temp file first so a failed download never leaves a broken plug.vim
    local plug_tmp
    make_tmp plug_tmp
    curl -fsSL --retry 3 --connect-timeout 10 -o "$plug_tmp" \
      https://raw.githubusercontent.com/junegunn/vim-plug/master/plug.vim ||
      die "could not download vim-plug"
    plug_vim_ok "$plug_tmp" || die "downloaded vim-plug is incomplete; run setup.sh again"
    as_user mkdir -p "$(dirname "$plug")"
    [[ -e "$plug" ]] && info "replacing incomplete $plug"
    install -m 0644 -o "$TARGET_USER" -g "$TARGET_GROUP" "$plug_tmp" "$plug"
    info "installed vim-plug: $plug"
  fi

  # Debian's neovim package also provides `vim` and `vi`; if it was installed first
  # (e.g. modern mode before legacy) it keeps them, so call Vim by its own name and
  # point both commands at it
  info "installing plugins (vim-plug)"
  if ! as_user vim.basic -E -s -i NONE -u "$TARGET_HOME/.vimrc" +PlugInstall +qall >/dev/null 2>&1; then
    warn "Vim plugin install failed; open vim and run :PlugInstall"
  fi
  update-alternatives --set vim /usr/bin/vim.basic >/dev/null
  update-alternatives --set vi /usr/bin/vim.basic >/dev/null

  set_default_editor /usr/bin/vim.basic
}

set_default_editor() {
  log "Setting $1 as the default editor"
  update-alternatives --set editor "$1" >/dev/null
  info "editor -> $1"
}

configure_zsh() {
  log "Configuring zsh"
  if [[ -d "$TARGET_HOME/.oh-my-zsh" ]]; then
    info "Oh My Zsh already installed"
  else
    local installer omz_log
    make_tmp installer
    make_tmp omz_log
    curl -fsSL --retry 3 https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh -o "$installer"
    chmod 0644 "$installer"
    if ! as_user env RUNZSH=no CHSH=no sh "$installer" --unattended >"$omz_log" 2>&1; then
      cat "$omz_log" >&2
      die "Oh My Zsh install failed"
    fi
    info "installed Oh My Zsh"
  fi

  local zsh current
  zsh="$(command -v zsh)"
  current="$(getent passwd "$TARGET_USER" | cut -d: -f7)"
  if [[ "$current" == "$zsh" ]]; then
    info "login shell already $zsh"
  else
    chsh -s "$zsh" "$TARGET_USER"
    info "login shell: $current -> $zsh"
  fi
}

# ---------------------------------------------------------------------------

main() {
  parse_args "$@"
  require_root
  check_os
  [[ $MODE == experimental ]] && check_arch
  resolve_user

  install_packages
  configure_sudo
  configure_ssh
  configure_tmux
  case $MODE in
    legacy) configure_vim ;;
    experimental)
      install_release_tools
      configure_neovim_experimental
      ;;
    *) configure_neovim ;;
  esac
  configure_zsh

  echo
  if [[ ${#WARNINGS[@]} -gt 0 ]]; then
    log "Done, with warnings:"
    printf '    - %s\n' "${WARNINGS[@]}"
  else
    log "Done ($MODE). Log in again as '$TARGET_USER' to start using zsh."
  fi
}

# run main only when executed, not when sourced (lets tests call single steps)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
