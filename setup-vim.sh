#!/usr/bin/env bash
#
# setup-vim.sh: switch the editor setup of the user who runs it. Run it again
# with another mode to toggle. Only the editor changes; for the rest (SSH, sudo,
# shell, tmux) see setup.sh. Safe to run more than once.
#
# Usage: setup-vim.sh [modern|legacy|experimental]
#   modern        (default) Debian's Neovim with the Lua config in files/nvim
#   legacy        Vim with the vimscript config in files/vim/vimrc
#   experimental  upstream Neovim with modern Lua plugins, the tree-sitter CLI and lumen
#
# Run it as your normal user: it re-runs itself with sudo and sets up the editor
# for the user who called sudo.
#
set -euo pipefail

VIM_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# the editor steps live in setup.sh (sourcing it runs nothing)
if ! declare -F configure_neovim >/dev/null; then
  # shellcheck source=setup.sh
  source "$(dirname "$VIM_SCRIPT")/setup.sh"
fi

vim_usage() {
  cat <<USAGE
Usage: setup-vim.sh [modern|legacy|experimental]

Switch your editor setup (run it again with another mode to toggle).

  modern        (default) Debian's Neovim with the Lua config
  legacy        Vim with the vimscript config (for old servers)
  experimental  upstream Neovim with modern Lua plugins (LSP, treesitter,
                telescope, ...), the tree-sitter CLI and lumen

Run it as your normal user; it uses sudo for the system parts.
USAGE
}

vim_parse_args() {
  [[ ${1:-} == -h || ${1:-} == --help ]] && { vim_usage; exit 0; }
  [[ $# -le 1 ]] || { vim_usage >&2; die "too many arguments"; }
  case "${1:-modern}" in
    modern | legacy | experimental) MODE="${1:-modern}" ;;
    *) vim_usage >&2; die "unknown mode: $1" ;;
  esac
}

# Not root yet: run again through sudo (passwordless after setup.sh).
reexec_with_sudo() {
  log "Re-running with sudo"
  exec sudo -- "$VIM_SCRIPT" "$@"
}

# The user to configure is the one who ran sudo.
vim_resolve_target() {
  TARGET_USER="${SUDO_USER:-}"
  if [[ -z $TARGET_USER || $TARGET_USER == root ]]; then
    die "run setup-vim.sh as the user whose editor to set up (it uses sudo), not as root"
  fi
}

install_editor_packages() {
  local editor
  read -ra editor <<<"$(editor_packages)"
  log "Installing packages: git curl ca-certificates ${editor[*]}"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get install -y -q git curl ca-certificates "${editor[@]}"
}

# Leaving experimental: /usr/local/bin comes first on PATH, so its nvim link would
# shadow Debian's /usr/bin/nvim. Only a link into $OPT_DIR is removed; the release
# itself stays, so switching back needs no download.
remove_upstream_nvim_link() {
  local link="$LOCAL_BIN/nvim" target
  [[ -L $link ]] || return 0
  target="$(readlink "$link")"
  if [[ $target == "$OPT_DIR"/nvim-* ]]; then
    rm -f "$link"
    info "removed: $link (upstream Neovim stays in $(dirname "$(dirname "$target")"))"
  fi
}

# Older experimental installs built treesitter parsers into ~/.local/share/nvim/site,
# which Debian's Neovim 0.10 also reads; they are too new for it.
move_aside_old_treesitter_parsers() {
  local site="$TARGET_HOME/.local/share/nvim/site" d
  for d in parser parser-info queries; do
    if [[ -e "$site/$d" ]]; then
      mv "$site/$d" "$site/$d.bak.$TIMESTAMP"
      info "backed up: $site/$d -> $site/$d.bak.$TIMESTAMP (built for experimental mode)"
    fi
  done
}

vim_main() {
  vim_parse_args "$@"
  is_root || reexec_with_sudo "$@"
  vim_resolve_target
  check_os
  [[ $MODE == experimental ]] && check_arch
  resolve_user

  install_editor_packages
  case $MODE in
    legacy) configure_vim ;;
    experimental)
      install_release_tools
      configure_neovim_experimental
      ;;
    modern)
      remove_upstream_nvim_link
      move_aside_old_treesitter_parsers
      configure_neovim
      ;;
  esac

  echo
  if [[ ${#WARNINGS[@]} -gt 0 ]]; then
    log "Done: editor is now $MODE, with warnings:"
    printf '    - %s\n' "${WARNINGS[@]}"
  else
    log "Done: editor is now $MODE."
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  vim_main "$@"
fi
