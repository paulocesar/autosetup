# shellcheck shell=bash
# Oh My Zsh and the login shell.

test_installs_oh_my_zsh_unattended_without_changing_shell_itself() {
  configure_zsh >/dev/null
  assert_dir "$HOME/.oh-my-zsh"
  assert_eq "RUNZSH=no CHSH=no args=--unattended" "$(cat "$HOME/.omz-installer-called")"
}

test_sets_zsh_as_login_shell() {
  configure_zsh >/dev/null
  assert_called "^chsh -s $SANDBOX/bin/zsh tester$"
}

test_skips_install_when_oh_my_zsh_exists() {
  mkdir -p "$HOME/.oh-my-zsh"
  configure_zsh >out
  assert_contains out "Oh My Zsh already installed"
  assert_not_called 'install\.sh'
}

test_no_chsh_when_shell_is_already_zsh() {
  export STUB_SHELL="$SANDBOX/bin/zsh"
  configure_zsh >out
  assert_contains out "login shell already"
  assert_not_called '^chsh'
}

test_installer_failure_stops_with_its_output() {
  printf 'echo "omz exploded" >&2\nexit 3\n' >"$SANDBOX/fixtures/omz"
  if run_step out configure_zsh; then fail "expected configure_zsh to fail"; fi
  assert_contains out "omz exploded"
  assert_contains out "Oh My Zsh install failed"
}
