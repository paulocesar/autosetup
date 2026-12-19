# shellcheck shell=bash
# tmux, Neovim (modern) and Vim (legacy) configuration.

# --- tmux ------------------------------------------------------------------

test_tmux_config_and_tpm_are_installed() {
  configure_tmux >/dev/null
  assert_same_file "$REPO_DIR/files/tmux/.tmux.conf" "$HOME/.tmux.conf"
  assert_dir "$HOME/.tmux/plugins/tpm/.git"
  assert_called '^git clone .*https://github.com/tmux-plugins/tpm'
}

test_tmux_backs_up_a_differing_config() {
  echo "# my old config" >"$HOME/.tmux.conf"
  configure_tmux >/dev/null
  assert_eq "# my old config" "$(cat "$HOME/.tmux.conf.bak.$TIMESTAMP")"
  assert_same_file "$REPO_DIR/files/tmux/.tmux.conf" "$HOME/.tmux.conf"
}

test_tmux_second_run_changes_nothing() {
  configure_tmux >/dev/null
  configure_tmux >out
  assert_contains out "unchanged: $HOME/.tmux.conf"
  assert_contains out "TPM already installed"
  assert_eq 1 "$(grep -c '^git clone' "$SANDBOX/calls.log")" "git clones"
}

# --- Neovim (modern) -------------------------------------------------------

test_neovim_installs_every_lua_file() {
  configure_neovim >/dev/null
  local f rel n=0
  while IFS= read -r f; do
    rel="${f#"$REPO_DIR/files/nvim/"}"
    assert_same_file "$f" "$HOME/.config/nvim/$rel"
    n=$((n + 1))
  done < <(find "$REPO_DIR/files/nvim" -type f)
  [[ $n -gt 0 ]] || fail "no files found in files/nvim"
  assert_dir "$HOME/.tmp"
}

test_neovim_installs_plugins_and_becomes_default_editor() {
  configure_neovim >/dev/null
  assert_called '^nvim --headless \+Lazy! sync \+qa'
  assert_called '^update-alternatives --set editor /usr/bin/nvim$'
}

test_neovim_moves_old_init_vim_aside() {
  mkdir -p "$HOME/.config/nvim"
  echo '" old vimscript' >"$HOME/.config/nvim/init.vim"
  configure_neovim >/dev/null
  assert_no_file "$HOME/.config/nvim/init.vim"
  assert_eq '" old vimscript' "$(cat "$HOME/.config/nvim/init.vim.bak.$TIMESTAMP")"
}

test_neovim_plugin_failure_is_only_a_warning() {
  export STUB_EDITOR_EXIT=1
  configure_neovim >/dev/null 2>&1
  [[ "${WARNINGS[*]}" == *":Lazy sync"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
  assert_called '^update-alternatives --set editor /usr/bin/nvim$'
}

test_neovim_second_run_changes_nothing() {
  configure_neovim >/dev/null
  configure_neovim >out
  assert_not_contains out "installed:"
  assert_not_contains out "backed up"
}

# --- Vim (legacy) ----------------------------------------------------------

PLUG() { printf '%s' "$HOME/.vim/autoload/plug.vim"; }

test_vim_installs_vimrc_and_vim_plug() {
  configure_vim >/dev/null
  assert_same_file "$REPO_DIR/files/vim/vimrc" "$HOME/.vimrc"
  assert_same_file "$SANDBOX/fixtures/plug" "$(PLUG)"
  assert_dir "$HOME/.tmp"
}

test_vim_installs_plugins_and_becomes_default_editor() {
  configure_vim >/dev/null
  assert_called '^vim -E -s -i NONE -u .*/\.vimrc \+PlugInstall \+qall$'
  assert_called '^update-alternatives --set editor /usr/bin/vim\.basic$'
}

test_vim_mode_does_not_touch_neovim_config() {
  configure_vim >/dev/null
  assert_no_file "$HOME/.config/nvim"
  assert_not_called '^nvim'
}

test_vim_replaces_a_truncated_plug_vim() {
  mkdir -p "$(dirname "$(PLUG)")"
  head -c 200 "$SANDBOX/fixtures/plug" >"$(PLUG)"
  configure_vim >out
  assert_contains out "replacing incomplete"
  assert_same_file "$SANDBOX/fixtures/plug" "$(PLUG)"
}

test_vim_cut_off_download_leaves_no_broken_plug_vim() {
  export STUB_CURL_FAIL=plug STUB_CURL_PARTIAL=1
  if run_step out configure_vim; then fail "expected configure_vim to fail"; fi
  assert_contains out "could not download vim-plug"
  assert_no_file "$(PLUG)"
}

test_vim_rejects_a_download_that_succeeds_but_is_incomplete() {
  export STUB_CURL_TRUNCATE=plug
  if run_step out configure_vim; then fail "expected configure_vim to fail"; fi
  assert_contains out "incomplete"
  assert_no_file "$(PLUG)"
}

test_vim_second_run_skips_download() {
  configure_vim >/dev/null
  configure_vim >out
  assert_contains out "vim-plug already installed"
  assert_contains out "unchanged: $HOME/.vimrc"
  assert_eq 1 "$(grep -c '^curl .*plug\.vim' "$SANDBOX/calls.log")" "vim-plug downloads"
}

test_vim_plugin_failure_is_only_a_warning() {
  export STUB_EDITOR_EXIT=1
  configure_vim >/dev/null 2>&1
  [[ "${WARNINGS[*]}" == *":PlugInstall"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
}
