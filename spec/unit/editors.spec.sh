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

# --- Neovim (experimental) -------------------------------------------------

# the experimental editor step runs after install_release_tools in main
configure_experimental() { install_release_tools >/dev/null && configure_neovim_experimental; }

test_experimental_installs_every_lua_file() {
  configure_experimental >/dev/null
  local f rel n=0
  while IFS= read -r f; do
    rel="${f#"$REPO_DIR/files/nvim-experimental/"}"
    assert_same_file "$f" "$HOME/.config/nvim/$rel"
    n=$((n + 1))
  done < <(find "$REPO_DIR/files/nvim-experimental" -type f)
  [[ $n -gt 0 ]] || fail "no files found in files/nvim-experimental"
  assert_dir "$HOME/.tmp"
}

test_experimental_installs_plugins_and_parsers_with_upstream_nvim() {
  configure_experimental >/dev/null
  assert_called '^opt-nvim --headless \+Lazy! sync \+qa$'
  assert_called '^opt-nvim --headless \+TSInstallConfigured \+qa$'
  assert_not_called '^nvim '   # never Debian's nvim
}

test_experimental_registers_upstream_nvim_as_default_editor() {
  configure_experimental >/dev/null
  assert_called "^update-alternatives --install /usr/bin/editor editor $LOCAL_BIN/nvim [0-9]+$"
  assert_called "^update-alternatives --set editor $LOCAL_BIN/nvim$"
}

test_experimental_plugin_failure_is_only_a_warning() {
  export STUB_EDITOR_EXIT=1
  configure_experimental >/dev/null 2>&1
  [[ "${WARNINGS[*]}" == *":Lazy sync"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
  assert_called "^update-alternatives --set editor $LOCAL_BIN/nvim$"
}

test_experimental_second_run_changes_nothing() {
  configure_experimental >/dev/null
  configure_experimental >out
  assert_not_contains out "installed:"
  assert_not_contains out "backed up"
}

test_switching_to_experimental_moves_modern_plugin_specs_aside() {
  # lazy.nvim imports every lua/plugins/*.lua, so ALE would run next to the LSP
  configure_neovim >/dev/null
  configure_experimental >out
  assert_no_file "$HOME/.config/nvim/lua/plugins/ale.lua"
  assert_file "$HOME/.config/nvim/lua/plugins/ale.lua.bak.$TIMESTAMP"
  assert_contains out "backed up: $HOME/.config/nvim/lua/plugins/ale.lua"
}

test_switching_back_to_modern_moves_experimental_plugin_specs_aside() {
  configure_experimental >/dev/null
  configure_neovim >/dev/null
  assert_no_file "$HOME/.config/nvim/lua/plugins/lsp.lua"
  assert_file "$HOME/.config/nvim/lua/plugins/lsp.lua.bak.$TIMESTAMP"
  assert_file "$HOME/.config/nvim/lua/plugins/ale.lua"
}

test_experimental_shares_the_editor_behaviour_files_with_modern() {
  # options, mappings, commands and colors are the same in both Neovim configs
  local f
  for f in init.lua lua/config/options.lua lua/config/keymaps.lua lua/config/commands.lua \
    lua/config/colors.lua lua/config/lazy.lua; do
    cmp -s "$REPO_DIR/files/nvim/$f" "$REPO_DIR/files/nvim-experimental/$f" ||
      fail "files/nvim/$f and files/nvim-experimental/$f differ"
  done
}

test_experimental_does_not_carry_over_the_old_vim_plugins() {
  local old
  for old in dense-analysis/ale preservim/nerdtree ctrlpvim/ctrlp.vim vim-airline/vim-airline \
    tpope/vim-surround tomtom/tcomment_vim pangloss/vim-javascript; do
    if grep -rqF "\"$old\"" "$REPO_DIR/files/nvim-experimental"; then
      fail "experimental config still uses $old"
    fi
  done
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
  # vim.basic, not `vim`: that may be Debian's Neovim (see below)
  assert_called '^vim\.basic -E -s -i NONE -u .*/\.vimrc \+PlugInstall \+qall$'
  assert_not_called '^vim '
  assert_called '^update-alternatives --set editor /usr/bin/vim\.basic$'
}

test_vim_makes_vim_and_vi_run_vim_basic() {
  # Debian's neovim package also provides the vim and vi commands; installed first
  # (modern mode before legacy), it keeps them, so `vim` would start Neovim
  configure_vim >/dev/null
  assert_called '^update-alternatives --set vim /usr/bin/vim\.basic$'
  assert_called '^update-alternatives --set vi /usr/bin/vim\.basic$'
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

# --- language support (all modes) --------------------------------------------
# Supported languages: javascript, typescript, go, lua, html, css, json, xml, jsx.
# Vim and Neovim ship syntax for all of them except TypeScript in Vim < 8.1.1486
# (Debian 10), so both classic configs add yats.vim. The editors are checked for
# real per language in spec/integration/in_container.sh.

test_vim_and_modern_neovim_add_typescript_syntax() {
  grep -qF "Plug 'HerringtonDarkholme/yats.vim'" "$REPO_DIR/files/vim/vimrc" ||
    fail "files/vim/vimrc lacks yats.vim (TypeScript syntax for old Vim)"
  grep -qF '"HerringtonDarkholme/yats.vim"' "$REPO_DIR/files/nvim/lua/plugins/languages.lua" ||
    fail "files/nvim/lua/plugins/languages.lua lacks yats.vim"
}

test_experimental_installs_parsers_for_every_supported_language() {
  # jsx is parsed by the javascript parser
  local lang
  for lang in javascript typescript go lua html css json xml; do
    grep -qE "^\s+\"$lang\",( |$)" "$REPO_DIR/files/nvim-experimental/lua/plugins/languages.lua" ||
      fail "experimental treesitter parsers lack $lang"
  done
}

test_experimental_enables_language_servers_found_on_path() {
  local server
  for server in ts_ls eslint gopls lua_ls html cssls jsonls lemminx; do
    grep -qF "\"$server\"" "$REPO_DIR/files/nvim-experimental/lua/plugins/lsp.lua" ||
      fail "experimental lsp.lua does not enable $server"
  done
}

test_experimental_keeps_its_parsers_out_of_the_shared_site_dir() {
  # parsers built by the tree-sitter CLI are too new for Debian's Neovim 0.10, which
  # also searches ~/.local/share/nvim/site, so experimental installs them elsewhere
  grep -qE 'install_dir = vim\.fn\.stdpath\("data"\) \.\. "/treesitter"' \
    "$REPO_DIR/files/nvim-experimental/lua/plugins/languages.lua" ||
    fail "experimental nvim-treesitter should install into stdpath('data')/treesitter"
}
