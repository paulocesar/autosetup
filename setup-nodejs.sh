#!/usr/bin/env bash
#
# setup-nodejs.sh: install nvm and the current Node.js LTS release (as the
# default node) for the user who runs it. Safe to run more than once; a later
# run also picks up a newer LTS release.
#
# Usage: setup-nodejs.sh      (as your normal user, not root)
#
set -euo pipefail

NODEJS_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# helpers (log, info, warn, die, make_tmp) live in setup.sh (sourcing it runs nothing)
if ! declare -F make_tmp >/dev/null; then
  # shellcheck source=setup.sh
  source "$NODEJS_SCRIPT_DIR/setup.sh"
fi

# Pinned nvm release; the installer is checked against this sha256.
# To upgrade, change the version and the sum of
# https://raw.githubusercontent.com/nvm-sh/nvm/<version>/install.sh
NVM_VERSION=v0.42.0
NVM_INSTALL_SHA256=0c41bdc6d7fb9aa87d07a6e2dbac8584bc0ef76d59a2bfab625a83fe36917b80

NVM_BLOCK_BEGIN="# BEGIN autosetup nvm"
NVM_BLOCK_END="# END autosetup nvm"

nodejs_usage() {
  cat <<USAGE
Usage: setup-nodejs.sh

Install nvm ($NVM_VERSION) and the Node.js LTS release, as the default node,
for the current user. Run it as your normal user, not root.
USAGE
}

nodejs_parse_args() {
  [[ ${1:-} == -h || ${1:-} == --help ]] && { nodejs_usage; exit 0; }
  [[ $# -eq 0 ]] || { nodejs_usage >&2; die "unexpected argument: $1"; }
}

nvm_dir() { printf '%s' "$HOME/.nvm"; }

# nvm ARGS...: run nvm in a plain bash (nvm.sh does not work under set -u)
nvm_cmd() {
  NVM_DIR="$(nvm_dir)" bash -c '. "$NVM_DIR/nvm.sh" && nvm "$@"' _ "$@"
}

install_nvm() {
  log "Installing nvm $NVM_VERSION"
  local dir installer out
  dir="$(nvm_dir)"
  if [[ -s "$dir/nvm.sh" ]] && [[ "$(nvm_cmd --version 2>/dev/null)" == "${NVM_VERSION#v}" ]]; then
    info "nvm $NVM_VERSION already installed"
    return 0
  fi

  make_tmp installer
  curl -fsSL --retry 3 --connect-timeout 10 -o "$installer" \
    "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" ||
    die "could not download the nvm installer"
  [[ "$(sha256sum "$installer" | cut -d' ' -f1)" == "$NVM_INSTALL_SHA256" ]] ||
    die "checksum mismatch for the nvm $NVM_VERSION installer; nothing was installed"

  # the installer refuses an NVM_DIR that does not exist; PROFILE=/dev/null keeps it
  # out of the shell files (configure_shell_nvm manages those)
  mkdir -p "$dir"
  make_tmp out
  if ! PROFILE=/dev/null NVM_DIR="$dir" bash "$installer" >"$out" 2>&1; then
    cat "$out" >&2
    die "nvm install failed"
  fi
  [[ -s "$dir/nvm.sh" ]] || die "nvm install finished but $dir/nvm.sh is missing"
  info "installed: nvm $NVM_VERSION ($dir)"
}

install_node_lts() {
  log "Installing the Node.js LTS release"
  local out
  make_tmp out
  if ! nvm_cmd install --lts >"$out" 2>&1; then
    cat "$out" >&2
    die "nvm install --lts failed"
  fi
  nvm_cmd alias default 'lts/*' >/dev/null
  info "default node: $(nvm_cmd version default 2>/dev/null || true)"
}

# write_nvm_block FILE LINES...: put the managed block (LINES) at the end of FILE,
# replacing an older one; leaves FILE alone if it is already up to date.
write_nvm_block() {
  local file="$1" new
  shift
  make_tmp new
  {
    if [[ -f $file ]]; then
      awk -v b="$NVM_BLOCK_BEGIN" -v e="$NVM_BLOCK_END" '
        $0 == b { skip = 1; next }
        skip && $0 == e { skip = 0; next }
        !skip' "$file"
    fi
    echo "$NVM_BLOCK_BEGIN"
    printf '%s\n' "$@"
    echo "$NVM_BLOCK_END"
  } >"$new"
  if [[ -f $file ]] && cmp -s "$new" "$file"; then
    info "unchanged: $file"
  else
    cat "$new" >"$file"   # keeps the file's owner and mode
    info "updated: $file"
  fi
}

configure_shell_nvm() {
  log "Loading nvm in new shells"
  # shellcheck disable=SC2016  # expanded by the shell that reads the file
  local load=('export NVM_DIR="$HOME/.nvm"' '[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"')
  # shellcheck disable=SC2016
  write_nvm_block "$HOME/.bashrc" "${load[@]}" '[ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"'
  if [[ -f "$HOME/.zshrc" ]]; then
    write_nvm_block "$HOME/.zshrc" "${load[@]}"
  else
    # a .zshrc made now would be replaced by the Oh My Zsh installer (setup.sh)
    warn "no ~/.zshrc yet: run setup-nodejs.sh again after setup.sh has set up zsh"
  fi
}

nodejs_main() {
  nodejs_parse_args "$@"
  if is_root; then
    die "run setup-nodejs.sh as your normal user, not root: nvm installs into your home"
  fi
  command -v curl >/dev/null || die "curl is missing (setup.sh installs it, or: sudo apt install curl ca-certificates)"

  install_nvm
  install_node_lts
  configure_shell_nvm

  echo
  if [[ ${#WARNINGS[@]} -gt 0 ]]; then
    log "Done, with warnings:"
    printf '    - %s\n' "${WARNINGS[@]}"
  else
    log "Done. Open a new shell (or run: source ~/.nvm/nvm.sh) to use node."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  nodejs_main "$@"
fi
