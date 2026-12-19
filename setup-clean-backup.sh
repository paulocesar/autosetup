#!/usr/bin/env bash
#
# setup-clean-backup.sh: remove the backups the setup scripts left in your home
# (<file>.bak.<timestamp>, made before replacing a file or switching editor modes).
# Separate from the other scripts; run it whenever you like.
#
# Usage: setup-clean-backup.sh [--dry-run]    (as your normal user, not root)
#
# Only these places are searched, and only names ending in .bak.<YYYYmmddHHMMSS>
# (the setup scripts' format) are removed:
#   ~/.tmux.conf.bak.*, ~/.vimrc.bak.*
#   ~/.config/nvim/**/*.bak.*
#   ~/.local/share/nvim/site/{parser,parser-info,queries}.bak.*
# System backups (/etc/ssh/sshd_config.bak.*) are kept.
#
set -euo pipefail

CLEAN_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# helpers (log, info, die) live in setup.sh (sourcing it runs nothing)
if ! declare -F log >/dev/null; then
  # shellcheck source=setup.sh
  source "$CLEAN_SCRIPT_DIR/setup.sh"
fi

CLEAN_DRY_RUN=0

clean_usage() {
  cat <<USAGE
Usage: setup-clean-backup.sh [--dry-run]

Remove the <file>.bak.<timestamp> backups that setup.sh and setup-vim.sh left in
your home (~/.tmux.conf, ~/.vimrc, ~/.config/nvim, ~/.local/share/nvim/site).

  -n, --dry-run   only list what would be removed

Run it as your normal user, not root.
USAGE
}

clean_parse_args() {
  [[ $# -le 1 ]] || { clean_usage >&2; die "too many arguments"; }
  case "${1:-}" in
    "") ;;
    -n | --dry-run) CLEAN_DRY_RUN=1 ;;
    -h | --help) clean_usage; exit 0 ;;
    *) clean_usage >&2; die "unknown option: $1" ;;
  esac
}

# find_backups: print (NUL-separated) every setup backup in $HOME
find_backups() {
  local d='[0-9]' ts
  ts="$d$d$d$d$d$d$d$d$d$d$d$d$d$d"   # YYYYmmddHHMMSS, as setup.sh's $TIMESTAMP
  local nvim="$HOME/.config/nvim" site="$HOME/.local/share/nvim/site"

  find "$HOME" -mindepth 1 -maxdepth 1 \
    \( -name ".tmux.conf.bak.$ts" -o -name ".vimrc.bak.$ts" \) -print0
  # -prune: a backed-up directory is removed whole, not searched
  [[ -d $nvim ]] && find "$nvim" -mindepth 1 -name "*.bak.$ts" -prune -print0
  [[ -d $site ]] && find "$site" -mindepth 1 -maxdepth 1 \
    \( -name "parser.bak.$ts" -o -name "parser-info.bak.$ts" -o -name "queries.bak.$ts" \) -print0
  return 0
}

clean_main() {
  clean_parse_args "$@"
  if is_root; then
    die "run setup-clean-backup.sh as your normal user, not root: the backups are in your home"
  fi

  local backups=() b
  mapfile -d '' -t backups < <(find_backups | sort -z)
  if [[ ${#backups[@]} -eq 0 ]]; then
    log "Cleaning setup backups: no backups found"
    return 0
  fi

  if [[ $CLEAN_DRY_RUN -eq 1 ]]; then
    log "Cleaning setup backups (dry run)"
    for b in "${backups[@]}"; do info "would remove: $b"; done
    log "${#backups[@]} backup(s) would be removed"
    return 0
  fi

  log "Cleaning setup backups"
  for b in "${backups[@]}"; do
    rm -rf -- "$b"   # a symlink is removed itself, never what it points to
    info "removed: $b"
  done
  log "Done: removed ${#backups[@]} backup(s)."
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  clean_main "$@"
fi
