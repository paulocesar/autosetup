# shellcheck shell=bash
# Whole runs of main(), every step together (still fully stubbed and sandboxed).

# main() requires root; in the sandbox we skip only that check. The subshell gives
# each run a fresh copy of the script's state (PACKAGES, WARNINGS, ...).
run_main_args() { # outfile args...
  local out="$1"
  shift
  local status=0
  # shellcheck disable=SC2317,SC2329  # require_root is called by main
  ( require_root() { :; }; main "$@" ) >"$out" 2>&1 || status=$?
  return "$status"
}

# run_main OUTFILE [mode]: main for the sandbox user "tester" (GitHub user tester-gh)
run_main() {
  local out="$1"
  shift
  run_main_args "$out" tester tester-gh "$@"
}

setup_main() { export STUB_USER=tester; }

test_full_modern_run() {
  setup_main
  run_main out || { cat out; fail "modern run failed"; }

  assert_contains out "Done (modern)"
  assert_called '^apt-get install .* neovim'
  assert_file "$SUDOERS_DIR/tester"
  assert_file "$HOME/.ssh/authorized_keys"
  assert_file "$SSHD_DROPIN"
  assert_file "$HOME/.tmux.conf"
  assert_file "$HOME/.config/nvim/init.lua"
  assert_no_file "$HOME/.vimrc"
  assert_dir "$HOME/.oh-my-zsh"
  assert_called '^update-alternatives --set editor /usr/bin/nvim$'
}

test_full_legacy_run() {
  setup_main
  run_main out legacy || { cat out; fail "legacy run failed"; }

  assert_contains out "Done (legacy)"
  assert_called '^apt-get install .* vim( |$)'
  assert_not_called 'neovim'
  assert_file "$HOME/.vimrc"
  assert_file "$HOME/.vim/autoload/plug.vim"
  assert_no_file "$HOME/.config/nvim"
  assert_called '^update-alternatives --set editor /usr/bin/vim\.basic$'
}

test_second_full_run_changes_nothing() {
  setup_main
  run_main out1 || { cat out1; fail "first run failed"; }
  run_main out2 || { cat out2; fail "second run failed"; }
  assert_not_contains out2 "installed:"
  assert_not_contains out2 "updated:"
  assert_not_contains out2 "backed up"
  assert_not_contains out2 "added 'Include"
}

test_second_legacy_run_changes_nothing() {
  setup_main
  run_main out1 legacy || { cat out1; fail "first run failed"; }
  run_main out2 legacy || { cat out2; fail "second run failed"; }
  assert_not_contains out2 "installed:"
  assert_not_contains out2 "updated:"
  assert_not_contains out2 "backed up"
}

test_full_run_never_calls_forbidden_commands() {
  setup_main
  run_main out || true
  run_main out legacy || true
  assert_not_called '^(sudo|su|useradd|usermod|userdel|passwd|reboot|shutdown|mount) '
}

test_uses_the_user_and_github_user_given_as_arguments() {
  export STUB_USER=alice
  run_main_args out alice alice-gh || { cat out; fail "run failed"; }
  assert_called '^curl .*https://github.com/alice-gh\.keys'
  assert_file "$SUDOERS_DIR/alice"
  assert_eq "alice ALL=(ALL) NOPASSWD:ALL" "$(cat "$SUDOERS_DIR/alice")"
  assert_called '^chsh -s .* alice$'
  assert_contains out "Log in again as 'alice'"
}

test_unknown_user_stops_before_changing_anything() {
  setup_main
  export STUB_USER=somebody-else
  if run_main out; then fail "expected an unknown user to fail"; fi
  assert_contains out "user 'tester' does not exist"
  assert_not_called '^apt-get'
}
