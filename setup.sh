#!/usr/bin/env bash
#
# autosetup: configure a fresh Debian machine for development.
# Run as root. Safe to run more than once. See README.md.
#
# Usage: setup.sh <user> <github-user> [modern|legacy]
#   user         existing local user to configure (e.g. paulo)
#   github-user  GitHub account whose public SSH keys may log in (e.g. paulocesar)
#   modern  (default) Neovim with the Lua config in files/nvim
#   legacy  Vim with the vimscript config in files/vim/vimrc, for old servers
#           whose Neovim is too old for the Lua config
#
set -euo pipefail

TARGET_USER=""   # local user to configure (1st argument)
GITHUB_USER=""   # GitHub account whose public keys may log in over SSH (2nd argument)
# Where the SSH public keys come from; defaults to https://github.com/$GITHUB_USER.keys
# (override, e.g. with a file:// URL, for tests)
AUTHORIZED_KEYS_URL="${AUTHORIZED_KEYS_URL:-}"

PACKAGES=(sudo git zsh tmux tmuxinator curl ca-certificates openssh-server)

MODE="modern"   # set by parse_args: modern (Neovim) or legacy (Vim)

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

# Run a command as the target user, from their home directory.
as_user() {
  (cd "$TARGET_HOME" && runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" USER="$TARGET_USER" "$@")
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
Usage: $0 <user> <github-user> [modern|legacy]

  user         existing local user to configure
  github-user  GitHub account whose public SSH keys may log in
               (https://github.com/<github-user>.keys)
  modern       (default) install Neovim with the Lua config
  legacy       install Vim with the vimscript config (for old servers)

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

install_packages() {
  if [[ $MODE == legacy ]]; then PACKAGES+=(vim); else PACKAGES+=(neovim); fi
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

configure_neovim() {
  log "Configuring Neovim"
  local src="$FILES_DIR/nvim" dest="$TARGET_HOME/.config/nvim"

  # nvim refuses to start with both init.vim and init.lua present
  if [[ -f "$dest/init.vim" ]]; then
    mv "$dest/init.vim" "$dest/init.vim.bak.$TIMESTAMP"
    info "backed up old vimscript config: $dest/init.vim.bak.$TIMESTAMP"
  fi

  local file rel
  while IFS= read -r -d '' file; do
    rel="${file#"$src"/}"
    install_file "$file" "$dest/$rel" 0644
  done < <(find "$src" -type f -print0 | sort -z)

  as_user mkdir -p "$TARGET_HOME/.tmp"   # swap/undo/backup dir used by the config

  info "installing plugins (lazy.nvim)"
  if ! as_user nvim --headless "+Lazy! sync" +qa >/dev/null 2>&1; then
    warn "Neovim plugin install failed; open nvim and run :Lazy sync"
  fi

  set_default_editor /usr/bin/nvim
}

# True if $1 is a complete plug.vim (a cut-off download lacks its last line).
plug_vim_ok() { [[ -f "$1" ]] && tail -n 5 "$1" | grep -q 'unlet s:cpo_save'; }

configure_vim() {
  log "Configuring Vim (legacy)"
  install_file "$FILES_DIR/vim/vimrc" "$TARGET_HOME/.vimrc" 0644
  as_user mkdir -p "$TARGET_HOME/.tmp"   # swap/undo/backup dir used by the config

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

  info "installing plugins (vim-plug)"
  if ! as_user vim -E -s -i NONE -u "$TARGET_HOME/.vimrc" +PlugInstall +qall >/dev/null 2>&1; then
    warn "Vim plugin install failed; open vim and run :PlugInstall"
  fi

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
  resolve_user

  install_packages
  configure_sudo
  configure_ssh
  configure_tmux
  if [[ $MODE == legacy ]]; then
    configure_vim
  else
    configure_neovim
  fi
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
