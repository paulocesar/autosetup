# shellcheck shell=bash
# SC2034: variables set here are read by the sourced scripts.
# SC2317/SC2329: is_root is called by setup-vim.sh.
# shellcheck disable=SC2034,SC2317,SC2329
# setup-vim.sh [modern|legacy|experimental]: switch the editor setup of the user
# who runs it, without touching anything else setup.sh configures.

# run_vim OUTFILE [mode]: vim_main as if re-run through sudo by the sandbox user
run_vim() {
  local out="$1"
  shift
  local status=0
  ( is_root() { true; }; SUDO_USER=tester vim_main "$@" ) >"$out" 2>&1 || status=$?
  return "$status"
}

# --- arguments ----------------------------------------------------------------

test_vim_script_default_mode_is_modern() {
  vim_parse_args
  assert_eq modern "$MODE"
}

test_vim_script_accepts_every_mode() {
  local m
  for m in modern legacy experimental; do
    vim_parse_args "$m"
    assert_eq "$m" "$MODE"
  done
}

test_vim_script_unknown_mode_fails_with_usage() {
  if run_step out vim_parse_args bogus; then fail "expected an unknown mode to fail"; fi
  assert_contains out "unknown mode: bogus"
  assert_contains out "Usage:"
}

test_vim_script_too_many_arguments_fail() {
  if run_step out vim_parse_args modern extra; then fail "expected two arguments to fail"; fi
  assert_contains out "too many arguments"
}

test_vim_script_help_prints_usage() {
  run_step out vim_parse_args --help || fail "--help should exit 0"
  assert_contains out "setup-vim.sh [modern|legacy|experimental]"
}

# --- privileges -----------------------------------------------------------------

test_vim_script_reruns_itself_with_sudo_when_not_root() {
  # sudo is a guard stub for setup.sh; here re-running through sudo is the point
  _stub sudo 'exit 0'
  run_step out bash "$REPO_DIR/setup-vim.sh" legacy || { cat out; fail "re-exec failed"; }
  assert_called "^sudo -- $REPO_DIR/setup-vim\\.sh legacy$"
  assert_not_called '^apt-get'
}

test_vim_script_bad_arguments_fail_before_sudo() {
  _stub sudo 'exit 0'
  if run_step out bash "$REPO_DIR/setup-vim.sh" bogus; then fail "expected failure"; fi
  assert_contains out "unknown mode: bogus"
  assert_not_called '^sudo'
}

test_vim_script_configures_the_user_who_ran_sudo() {
  SUDO_USER=alice
  vim_resolve_target
  assert_eq alice "$TARGET_USER"
}

test_vim_script_refuses_plain_root() {
  # as root without sudo there is no user to configure
  unset SUDO_USER
  if run_step out vim_resolve_target; then fail "expected plain root to fail"; fi
  assert_contains out "run setup-vim.sh as the user"
  SUDO_USER=root
  if run_step out vim_resolve_target; then fail "expected SUDO_USER=root to fail"; fi
}

# --- modes ------------------------------------------------------------------------

test_vim_script_modern_installs_neovim_and_its_config() {
  run_vim out modern || { cat out; fail "modern failed"; }
  assert_called '^apt-get install -y -q git curl ca-certificates neovim$'
  assert_file "$HOME/.config/nvim/lua/plugins/ale.lua"
  assert_called '^nvim --headless \+Lazy! sync \+qa$'
  assert_called '^update-alternatives --set editor /usr/bin/nvim$'
  assert_contains out "Done: editor is now modern"
}

test_vim_script_legacy_installs_vim_and_its_config() {
  run_vim out legacy || { cat out; fail "legacy failed"; }
  assert_called '^apt-get install -y -q git curl ca-certificates vim$'
  assert_same_file "$REPO_DIR/files/vim/vimrc" "$HOME/.vimrc"
  assert_called '^update-alternatives --set editor /usr/bin/vim\.basic$'
}

test_vim_script_experimental_installs_upstream_neovim() {
  run_vim out experimental || { cat out; fail "experimental failed"; }
  assert_called '^apt-get install -y -q git curl ca-certificates build-essential ripgrep fd-find unzip$'
  [[ -x "$LOCAL_BIN/nvim" ]] || fail "expected the upstream nvim in $LOCAL_BIN"
  assert_file "$HOME/.config/nvim/lua/plugins/lsp.lua"
  assert_called "^update-alternatives --set editor $LOCAL_BIN/nvim$"
}

test_vim_script_experimental_checks_the_architecture_first() {
  MACHINE_ARCH=armv7l
  if run_vim out experimental; then fail "expected armv7l to fail"; fi
  assert_contains out "unsupported architecture"
  assert_not_called '^apt-get'
}

test_vim_script_touches_nothing_but_the_editor() {
  run_vim out modern || { cat out; fail "modern failed"; }
  run_vim out legacy || { cat out; fail "legacy failed"; }
  run_vim out experimental || { cat out; fail "experimental failed"; }
  assert_not_called '^(sshd|systemctl|visudo|chsh) '
  assert_not_called '^curl .*(\.keys|ohmyzsh)'
  assert_not_called '^git clone .*tmux-plugins'
  assert_not_called '^apt-get install .*(openssh-server|zsh|tmux|sudo)'
  [[ -z "$(ls -A "$SUDOERS_DIR")" ]] || fail "sudoers.d was changed"
  assert_no_file "$SSHD_DROPIN"
}

# --- switching ----------------------------------------------------------------------

test_vim_script_back_to_modern_unlinks_the_upstream_nvim() {
  # /usr/local/bin comes first on PATH: the link would shadow Debian's /usr/bin/nvim
  run_vim out experimental || { cat out; fail "experimental failed"; }
  run_vim out modern || { cat out; fail "modern failed"; }
  assert_no_file "$LOCAL_BIN/nvim"
  assert_contains out "removed: $LOCAL_BIN/nvim"
  assert_dir "$OPT_DIR/nvim-$NVIM_VERSION"   # kept: switching back needs no download
  [[ -L "$LOCAL_BIN/tree-sitter" && -L "$LOCAL_BIN/lumen" ]] || fail "tree-sitter and lumen should stay"
  assert_file "$HOME/.config/nvim/lua/plugins/lsp.lua.bak.$TIMESTAMP"
}

test_vim_script_modern_leaves_a_foreign_nvim_alone() {
  mkdir -p "$LOCAL_BIN"
  printf '#!/bin/sh\n' >"$LOCAL_BIN/nvim"
  run_vim out modern || { cat out; fail "modern failed"; }
  assert_file "$LOCAL_BIN/nvim"
}

test_vim_script_modern_leaves_a_foreign_nvim_link_alone() {
  # e.g. a self-built Neovim linked from elsewhere: only links into $OPT_DIR are ours
  mkdir -p "$LOCAL_BIN" "$SANDBOX/own/bin"
  printf '#!/bin/sh\n' >"$SANDBOX/own/bin/nvim"
  ln -s "$SANDBOX/own/bin/nvim" "$LOCAL_BIN/nvim"
  run_vim out modern || { cat out; fail "modern failed"; }
  assert_eq "$SANDBOX/own/bin/nvim" "$(readlink "$LOCAL_BIN/nvim")" "foreign link"
}

test_vim_script_modern_moves_old_experimental_parsers_aside() {
  # older experimental installs built parsers into site/, which Neovim 0.10 also reads
  local site="$HOME/.local/share/nvim/site"
  mkdir -p "$site/parser" "$site/parser-info" "$site/queries/lua"
  run_vim out modern || { cat out; fail "modern failed"; }
  local d
  for d in parser parser-info queries; do
    assert_no_file "$site/$d"
    assert_dir "$site/$d.bak.$TIMESTAMP"
  done
}

test_vim_script_switching_back_and_forth_then_rerun_changes_nothing() {
  local m
  for m in experimental legacy modern experimental; do
    run_vim out "$m" || { cat out; fail "$m failed"; }
  done
  run_vim out experimental || { cat out; fail "rerun failed"; }
  assert_not_contains out "installed:"
  assert_not_contains out "linked:"
  assert_not_contains out "removed:"
  assert_not_contains out "backed up"
}
