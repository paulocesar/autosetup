# shellcheck shell=bash
# SC2016: stub bodies and bash -c scripts are single-quoted on purpose.
# SC2034: variables set here are read by the sourced scripts.
# SC2317/SC2329: is_root is called by setup-vim.sh.
# shellcheck disable=SC2016,SC2034,SC2317,SC2329
# setup-vim.sh [modern|legacy|experimental] [config]: switch the editor setup of the user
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
  if run_step out vim_parse_args modern config extra; then fail "expected three arguments to fail"; fi
  assert_contains out "too many arguments"
}

test_vim_script_help_prints_usage() {
  run_step out vim_parse_args --help || fail "--help should exit 0"
  assert_contains out "setup-vim.sh [modern|legacy|experimental]"
  assert_contains out "setup-vim.sh <modern|legacy|experimental> config"
}

test_vim_script_accepts_config_after_every_mode() {
  local m
  vim_parse_args modern
  assert_eq 0 "$CONFIG_ONLY"
  for m in modern legacy experimental; do
    vim_parse_args "$m" config
    assert_eq "$m" "$MODE"
    assert_eq 1 "$CONFIG_ONLY"
  done
}

test_vim_script_config_without_a_mode_fails() {
  # defaulting to modern could replace an experimental config by accident
  if run_step out vim_parse_args config; then fail "expected a lone config to fail"; fi
  assert_contains out "config needs a mode"
  assert_contains out "Usage:"
}

test_vim_script_unknown_second_argument_fails() {
  if run_step out vim_parse_args modern bogus; then fail "expected an unknown option to fail"; fi
  assert_contains out "unknown option: bogus"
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

# --- config only ----------------------------------------------------------------------

# run_vim_config OUTFILE mode: "setup-vim.sh MODE config" as the normal user
run_vim_config() {
  local out="$1"
  shift
  local status=0
  _stub id 'case $1 in -gn) echo testgrp ;; -un) echo tester ;; *) exec /usr/bin/id "$@" ;; esac'
  ( is_root() { false; }; unset SUDO_USER; vim_main "$@" config ) >"$out" 2>&1 || status=$?
  return "$status"
}

# the only commands config mode may run (of those that are stubbed)
assert_only_config_calls() {
  if grep -vE '^(id|getent|install) ' "$SANDBOX/calls.log" >&2; then
    fail "config mode ran more than the config copy"
  fi
}

# stand-ins for what a full install leaves behind
fake_editors() {
  mkdir -p "$LOCAL_BIN" "$HOME/.vim/autoload"
  printf '#!/bin/sh\n' >"$LOCAL_BIN/nvim"
  chmod +x "$LOCAL_BIN/nvim"
  cp "$SANDBOX/fixtures/plug" "$HOME/.vim/autoload/plug.vim"
}

test_vim_script_config_copies_only_the_files_of_each_mode() {
  local m
  fake_editors
  for m in modern experimental legacy; do
    run_vim_config out "$m" || { cat out; fail "$m config failed"; }
    assert_only_config_calls
    assert_contains out "Done: $m config installed"
    assert_not_contains out "with warnings"
    case $m in
      modern) assert_same_file "$REPO_DIR/files/nvim/lua/plugins/ale.lua" "$HOME/.config/nvim/lua/plugins/ale.lua" ;;
      experimental)
        assert_same_file "$REPO_DIR/files/nvim-experimental/lua/plugins/lsp.lua" "$HOME/.config/nvim/lua/plugins/lsp.lua"
        assert_no_file "$HOME/.config/nvim/lua/plugins/ale.lua"
        assert_file "$HOME/.config/nvim/lua/plugins/ale.lua.bak.$TIMESTAMP"
        ;;
      legacy) assert_same_file "$REPO_DIR/files/vim/vimrc" "$HOME/.vimrc" ;;
    esac
  done
  assert_dir "$HOME/.tmp"
  assert_no_file "$OPT_DIR"
}

test_vim_script_config_backs_up_edits_and_a_rerun_changes_nothing() {
  local m
  echo '" mine' >"$HOME/.vimrc"
  run_vim_config out legacy || { cat out; fail "legacy config failed"; }
  assert_contains "$HOME/.vimrc.bak.$TIMESTAMP" '" mine'
  run_vim_config out modern || { cat out; fail "modern config failed"; }
  for m in legacy modern; do
    run_vim_config out "$m" || { cat out; fail "$m rerun failed"; }
    assert_contains out "unchanged:"
    assert_not_contains out "installed: "
    assert_not_contains out "backed up"
  done
}

test_vim_script_config_leaves_the_nvim_link_and_parsers_alone() {
  run_vim out experimental || { cat out; fail "experimental failed"; }
  mkdir -p "$HOME/.local/share/nvim/site/parser"
  run_vim_config out modern || { cat out; fail "modern config failed"; }
  [[ -L "$LOCAL_BIN/nvim" ]] || fail "the nvim link was removed"
  assert_dir "$HOME/.local/share/nvim/site/parser"
}

test_vim_script_config_warns_when_the_editor_is_missing() {
  run_vim_config out experimental || { cat out; fail "a missing editor should only warn"; }
  assert_contains out "$LOCAL_BIN/nvim is not installed"
  assert_contains out "setup-vim.sh experimental"
  assert_file "$HOME/.config/nvim/lua/plugins/lsp.lua"

  run_vim_config out legacy || { cat out; fail "a missing vim-plug should only warn"; }
  assert_contains out "vim-plug is not installed"
  assert_file "$HOME/.vimrc"

  DEBIAN_NVIM="$SANDBOX/none/nvim" VIM_BASIC="$SANDBOX/none/vim.basic"
  run_vim_config out modern || { cat out; fail "modern config failed"; }
  assert_contains out "$DEBIAN_NVIM is not installed"
  run_vim_config out legacy || { cat out; fail "legacy config failed"; }
  assert_contains out "$VIM_BASIC is not installed"
}

test_vim_script_config_through_sudo_configures_the_calling_user() {
  run_vim out modern config || { cat out; fail "modern config failed"; }
  assert_file "$HOME/.config/nvim/init.lua"
  assert_called '^runuser -u tester -- '   # directories are made as the user, not root
  assert_not_called '^(sudo|apt-get|nvim|update-alternatives)'
}

test_vim_script_config_refuses_plain_root() {
  if run_step out bash -c 'source "$1"; is_root() { true; }; unset SUDO_USER; vim_main modern config' _ "$REPO_DIR/setup-vim.sh"; then
    fail "expected plain root to fail"
  fi
  assert_contains out "run setup-vim.sh as the user"
  assert_no_file "$HOME/.config/nvim"
}
