# shellcheck shell=bash
# SC2016: shell code and rc-file lines are single-quoted on purpose.
# SC2034: variables set here are read by the sourced scripts.
# SC2317/SC2329: is_root is called by setup-nodejs.sh.
# shellcheck disable=SC2016,SC2034,SC2317,SC2329
# setup-nodejs.sh: nvm and the Node.js LTS release for the user who runs it.

run_node() { # outfile [args]
  local out="$1"
  shift
  local status=0
  ( is_root() { false; }; nodejs_main "$@" ) >"$out" 2>&1 || status=$?
  return "$status"
}

NVM_BLOCK_BEGIN="# BEGIN autosetup nvm"

test_node_refuses_to_run_as_root() {
  # nvm lives in the user's home: as root it would end up in /root
  if run_step out bash -c 'source "$1"; is_root() { true; }; nodejs_main' _ "$REPO_DIR/setup-nodejs.sh"; then
    fail "expected root to be refused"
  fi
  assert_contains out "run setup-nodejs.sh as your normal user"
  assert_not_called '^curl'
}

test_node_takes_no_arguments() {
  if run_node out extra; then fail "expected an argument to fail"; fi
  assert_contains out "Usage:"
  run_node out --help || fail "--help should exit 0"
  assert_contains out "setup-nodejs.sh"
}

test_node_installs_the_pinned_nvm_without_letting_it_edit_shell_files() {
  run_node out || { cat out; fail "run failed"; }
  assert_called "^curl .*https://raw\\.githubusercontent\\.com/nvm-sh/nvm/$NVM_VERSION/install\\.sh"
  assert_file "$HOME/.nvm/nvm.sh"
  assert_eq "PROFILE=/dev/null NVM_DIR=$HOME/.nvm" "$(cat "$HOME/.nvm-installer-called")" "installer env"
  assert_contains out "installed: nvm $NVM_VERSION"
}

test_node_pins_a_real_installer_checksum() {
  grep -qE '^NVM_INSTALL_SHA256=[0-9a-f]{64}$' "$REPO_DIR/setup-nodejs.sh" ||
    fail "setup-nodejs.sh must pin the sha256 of the nvm installer"
}

test_node_rejects_an_installer_with_a_wrong_checksum() {
  NVM_INSTALL_SHA256=0000000000000000000000000000000000000000000000000000000000000000
  if run_node out; then fail "expected a checksum mismatch to fail"; fi
  assert_contains out "checksum mismatch"
  assert_no_file "$HOME/.nvm-installer-called"
}

test_node_failed_installer_download_stops() {
  export STUB_CURL_FAIL=nvm
  if run_node out; then fail "expected a failed download to fail"; fi
  assert_contains out "could not download the nvm installer"
  assert_no_file "$HOME/.nvm-installer-called"
}

test_node_installs_lts_and_makes_it_the_default() {
  run_node out || { cat out; fail "run failed"; }
  assert_called '^nvm install --lts$'
  assert_called '^nvm alias default lts/\*$'
}

test_node_lts_failure_stops_with_an_error() {
  export STUB_NVM_EXIT=1
  if run_node out; then fail "expected nvm failure to fail"; fi
  assert_contains out "nvm install --lts failed"
}

test_node_skips_the_installer_when_the_pinned_nvm_is_there() {
  run_node out || { cat out; fail "first run failed"; }
  rm "$HOME/.nvm-installer-called"
  run_node out || { cat out; fail "second run failed"; }
  assert_contains out "nvm $NVM_VERSION already installed"
  assert_no_file "$HOME/.nvm-installer-called"
  assert_eq 1 "$(grep -c '^curl ' "$SANDBOX/calls.log")" "installer downloads"
}

test_node_upgrades_an_older_nvm() {
  run_node out || { cat out; fail "first run failed"; }
  rm "$HOME/.nvm-installer-called"
  export STUB_NVM_VERSION=0.1.0
  run_node out || { cat out; fail "second run failed"; }
  assert_file "$HOME/.nvm-installer-called"
}

test_node_loads_nvm_in_bash_and_zsh() {
  echo 'export ZSH="$HOME/.oh-my-zsh"' >"$HOME/.zshrc"
  run_node out || { cat out; fail "run failed"; }
  local rc
  for rc in .bashrc .zshrc; do
    assert_contains "$HOME/$rc" "$NVM_BLOCK_BEGIN"
    assert_contains "$HOME/$rc" 'export NVM_DIR="$HOME/.nvm"'
    assert_contains "$HOME/$rc" '. "$NVM_DIR/nvm.sh"'
  done
  assert_contains "$HOME/.zshrc" 'export ZSH="$HOME/.oh-my-zsh"'   # rest of the file kept
}

test_node_without_zshrc_only_writes_bashrc_and_warns() {
  run_node out || { cat out; fail "run failed"; }
  assert_contains "$HOME/.bashrc" "$NVM_BLOCK_BEGIN"
  assert_no_file "$HOME/.zshrc"   # Oh My Zsh would replace a .zshrc created now
  assert_contains out "no ~/.zshrc"
}

test_node_second_run_changes_nothing() {
  echo '# zsh' >"$HOME/.zshrc"
  run_node out || { cat out; fail "first run failed"; }
  cp "$HOME/.bashrc" "$SANDBOX/bashrc.1"
  cp "$HOME/.zshrc" "$SANDBOX/zshrc.1"
  run_node out || { cat out; fail "second run failed"; }
  assert_same_file "$SANDBOX/bashrc.1" "$HOME/.bashrc"
  assert_same_file "$SANDBOX/zshrc.1" "$HOME/.zshrc"
  assert_not_contains out "installed:"
  assert_not_contains out "updated:"
}

test_node_replaces_an_outdated_nvm_block() {
  printf '# mine\n%s\nold line\n# END autosetup nvm\n# after\n' "$NVM_BLOCK_BEGIN" >"$HOME/.bashrc"
  run_node out || { cat out; fail "run failed"; }
  assert_not_contains "$HOME/.bashrc" "old line"
  assert_eq 1 "$(grep -c "$NVM_BLOCK_BEGIN" "$HOME/.bashrc")" "nvm blocks"
  assert_contains "$HOME/.bashrc" "# mine"
  assert_contains "$HOME/.bashrc" "# after"
}

test_node_never_uses_root_tools() {
  echo '# zsh' >"$HOME/.zshrc"
  run_node out || { cat out; fail "run failed"; }
  assert_not_called '^(sudo|apt-get|runuser|install|chsh|update-alternatives) '
}
