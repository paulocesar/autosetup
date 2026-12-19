# shellcheck shell=bash
# SC2016: shell code is single-quoted on purpose.
# SC2034: variables set here are read by the sourced scripts.
# SC2317/SC2329: is_root is called by setup-clean-backup.sh.
# shellcheck disable=SC2016,SC2034,SC2317,SC2329
# setup-clean-backup.sh [--dry-run]: remove the <file>.bak.<timestamp> backups the
# setup scripts left in the user's home, and nothing else.

TS=20261219080730

run_clean() { # outfile [args]
  local out="$1"
  shift
  local status=0
  ( is_root() { false; }; clean_main "$@" ) >"$out" 2>&1 || status=$?
  return "$status"
}

# make_backups: one backup of every kind the setup scripts create, next to live files
make_backups() {
  local nvim="$HOME/.config/nvim" site="$HOME/.local/share/nvim/site"
  mkdir -p "$nvim/lua/plugins" "$nvim/lua/config" "$site/parser"
  echo live >"$nvim/lua/plugins/editing.lua"
  echo old >"$nvim/lua/plugins/editing.lua.bak.$TS"
  echo old >"$nvim/lua/plugins/ale.lua.bak.$TS"
  echo old >"$nvim/lua/config/options.lua.bak.$TS"
  echo old >"$nvim/init.vim.bak.$TS"
  echo live >"$HOME/.tmux.conf"
  echo old >"$HOME/.tmux.conf.bak.$TS"
  echo old >"$HOME/.vimrc.bak.$TS"
  mkdir -p "$site/parser.bak.$TS" "$site/queries.bak.$TS/lua" "$site/parser-info.bak.$TS"
  echo so >"$site/parser.bak.$TS/lua.so"
  echo q >"$site/queries.bak.$TS/lua/highlights.scm"
}

BACKUPS=(
  ".config/nvim/lua/plugins/editing.lua.bak.$TS"
  ".config/nvim/lua/plugins/ale.lua.bak.$TS"
  ".config/nvim/lua/config/options.lua.bak.$TS"
  ".config/nvim/init.vim.bak.$TS"
  ".tmux.conf.bak.$TS"
  ".vimrc.bak.$TS"
  ".local/share/nvim/site/parser.bak.$TS"
  ".local/share/nvim/site/queries.bak.$TS"
  ".local/share/nvim/site/parser-info.bak.$TS"
)

test_clean_removes_every_kind_of_setup_backup() {
  make_backups
  run_clean out || { cat out; fail "clean failed"; }
  local b
  for b in "${BACKUPS[@]}"; do
    assert_no_file "$HOME/$b"
    assert_contains out "removed: $HOME/$b"
  done
  assert_contains out "removed 9 backup(s)"
}

test_clean_keeps_the_live_files() {
  make_backups
  run_clean out || { cat out; fail "clean failed"; }
  assert_eq live "$(cat "$HOME/.config/nvim/lua/plugins/editing.lua")" "editing.lua"
  assert_eq live "$(cat "$HOME/.tmux.conf")" ".tmux.conf"
  assert_dir "$HOME/.local/share/nvim/site/parser"
}

test_clean_keeps_backups_it_did_not_make() {
  # other names, other timestamp formats, other places: not ours
  mkdir -p "$HOME/.config/nvim/lua" "$HOME/project" "$HOME/.local/share/nvim/lazy/x"
  local keep=(
    ".config/nvim/lua/notes.bak"
    ".config/nvim/lua/notes.lua.bak.2026"
    ".config/nvim/lua/notes.lua.bak.${TS}x"
    ".config/nvim/lua/notes.lua.backup.$TS"
    ".bashrc.bak.$TS"
    "project/main.js.bak.$TS"
    ".local/share/nvim/lazy/x/file.bak.$TS"
  )
  local k
  for k in "${keep[@]}"; do echo keep >"$HOME/$k"; done
  run_clean out || { cat out; fail "clean failed"; }
  for k in "${keep[@]}"; do assert_file "$HOME/$k"; done
}

test_clean_dry_run_lists_but_removes_nothing() {
  make_backups
  run_clean out --dry-run || { cat out; fail "dry run failed"; }
  local b
  for b in "${BACKUPS[@]}"; do
    [[ -e "$HOME/$b" ]] || fail "dry run removed $b"
    assert_contains out "would remove: $HOME/$b"
  done
  assert_not_contains out "removed:"
  assert_contains out "9 backup(s) would be removed"
}

test_clean_with_nothing_to_do_says_so() {
  run_clean out || { cat out; fail "clean failed"; }
  assert_contains out "no backups found"
}

test_clean_second_run_finds_nothing() {
  make_backups
  run_clean out || { cat out; fail "first run failed"; }
  run_clean out || { cat out; fail "second run failed"; }
  assert_contains out "no backups found"
}

test_clean_removes_a_symlinked_backup_but_not_its_target() {
  mkdir -p "$HOME/.config/nvim/lua/plugins" "$SANDBOX/elsewhere"
  echo precious >"$SANDBOX/elsewhere/file"
  ln -s "$SANDBOX/elsewhere" "$HOME/.config/nvim/lua/plugins/dir.bak.$TS"
  run_clean out || { cat out; fail "clean failed"; }
  assert_no_file "$HOME/.config/nvim/lua/plugins/dir.bak.$TS"
  assert_eq precious "$(cat "$SANDBOX/elsewhere/file")" "symlink target"
}

test_clean_refuses_to_run_as_root() {
  # backups are in the user's home; as root it would look in /root
  make_backups
  if run_step out bash -c 'source "$1"; is_root() { true; }; clean_main' _ "$REPO_DIR/setup-clean-backup.sh"; then
    fail "expected root to be refused"
  fi
  assert_contains out "run setup-clean-backup.sh as your normal user"
  assert_file "$HOME/.vimrc.bak.$TS"
}

test_clean_arguments() {
  if run_clean out --bogus; then fail "expected an unknown option to fail"; fi
  assert_contains out "Usage:"
  run_clean out --help || fail "--help should exit 0"
  assert_contains out "setup-clean-backup.sh [--dry-run]"
  run_clean out -n || { cat out; fail "-n should be accepted"; }
}

test_clean_leaves_system_backups_alone() {
  # the sshd_config backup records the config before key-only login: kept
  echo old >"$SSHD_CONFIG.bak.$TS"
  make_backups
  run_clean out || { cat out; fail "clean failed"; }
  assert_file "$SSHD_CONFIG.bak.$TS"
  assert_not_called '^(sudo|runuser|install|apt-get) '
}
