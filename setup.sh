#!/usr/bin/env bash
#
# autosetup: configure a fresh Debian machine for development.
# Run as root. Safe to run more than once. See README.md.
#
set -euo pipefail

TARGET_USER="${TARGET_USER:-paulo}"        # local user to configure
GITHUB_USER="${GITHUB_USER:-paulocesar}"   # GitHub account whose public keys may log in over SSH

PACKAGES=(sudo git zsh neovim tmux tmuxinator curl ca-certificates openssh-server)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILES_DIR="$SCRIPT_DIR/files"
TIMESTAMP="$(date +%Y%m%d%H%M%S)"
SSHD_DROPIN=/etc/ssh/sshd_config.d/00-autosetup.conf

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

require_root() {
  [[ $EUID -eq 0 ]] || die "run as root (e.g. 'su -' then run this script, or 'sudo $0')"
}

check_os() {
  if [[ -r /etc/os-release ]] && grep -q '^ID=debian' /etc/os-release; then
    return 0
  fi
  warn "this does not look like Debian; continuing anyway"
}

resolve_user() {
  local entry
  entry="$(getent passwd "$TARGET_USER")" ||
    die "user '$TARGET_USER' does not exist; create it first (adduser $TARGET_USER) or set TARGET_USER"
  TARGET_HOME="$(cut -d: -f6 <<<"$entry")"
  TARGET_GROUP="$(id -gn "$TARGET_USER")"
  [[ -d "$TARGET_HOME" ]] || die "home directory $TARGET_HOME of '$TARGET_USER' does not exist"
  [[ -d "$FILES_DIR" ]] || die "missing $FILES_DIR; run setup.sh from a full clone of the repository"
}

# ---------------------------------------------------------------------------
# steps
# ---------------------------------------------------------------------------

install_packages() {
  log "Installing packages: ${PACKAGES[*]}"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -y -q "${PACKAGES[@]}"
}

configure_sudo() {
  log "Allowing '$TARGET_USER' to use sudo without a password"
  local dest="/etc/sudoers.d/$TARGET_USER" tmp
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
  local url="https://github.com/$GITHUB_USER.keys"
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

  local tmp
  make_tmp tmp
  cat >"$tmp" <<'EOF'
# Managed by autosetup (setup.sh). Only public-key logins are allowed.
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF

  if [[ -f "$SSHD_DROPIN" ]] && cmp -s "$tmp" "$SSHD_DROPIN"; then
    info "unchanged: $SSHD_DROPIN"
    return 0
  fi

  local backup=""
  if [[ -f "$SSHD_DROPIN" ]]; then
    make_tmp backup
    cp -p "$SSHD_DROPIN" "$backup"
  fi
  install -m 0644 -o root -g root "$tmp" "$SSHD_DROPIN"

  mkdir -p /run/sshd   # sshd -t needs the privilege separation dir
  if ! sshd -t; then
    if [[ -n "$backup" ]]; then cp -p "$backup" "$SSHD_DROPIN"; else rm -f "$SSHD_DROPIN"; fi
    die "sshd rejected the new configuration; it was rolled back"
  fi
  info "installed: $SSHD_DROPIN"

  if has_systemd; then
    systemctl reload-or-restart ssh
    info "sshd reloaded"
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

  log "Setting Neovim as the default editor"
  update-alternatives --set editor /usr/bin/nvim >/dev/null
  info "editor -> /usr/bin/nvim"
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
  require_root
  check_os
  resolve_user

  install_packages
  configure_sudo
  configure_ssh
  configure_tmux
  configure_neovim
  configure_zsh

  echo
  if [[ ${#WARNINGS[@]} -gt 0 ]]; then
    log "Done, with warnings:"
    printf '    - %s\n' "${WARNINGS[@]}"
  else
    log "Done. Log in again as '$TARGET_USER' to start using zsh."
  fi
}

# run main only when executed, not when sourced (lets tests call single steps)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
