# shellcheck shell=bash
# SC2034: variables set here are read by the sourced setup.sh.
# shellcheck disable=SC2034
# Passwordless sudo rule in sudoers.d.

test_writes_passwordless_rule_with_mode_0440() {
  configure_sudo >/dev/null
  local rule="$SUDOERS_DIR/tester"
  assert_file "$rule"
  assert_eq "tester ALL=(ALL) NOPASSWD:ALL" "$(cat "$rule")"
  assert_mode "$rule" 440
}

test_second_run_leaves_rule_unchanged() {
  configure_sudo >/dev/null
  configure_sudo >out
  assert_contains out "unchanged: $SUDOERS_DIR/tester"
}

test_rule_that_fails_visudo_is_never_installed() {
  TARGET_USER='not valid,,'
  if run_step out configure_sudo; then fail "expected an invalid rule to be rejected"; fi
  assert_contains out "failed validation"
  [[ -z "$(ls -A "$SUDOERS_DIR")" ]] || fail "sudoers.d should be empty"
}

test_username_with_a_dot_gets_a_file_sudo_will_read() {
  # sudo skips files in sudoers.d whose names contain a dot
  TARGET_USER=john.doe
  configure_sudo >/dev/null
  assert_file "$SUDOERS_DIR/john_doe"
  assert_eq "john.doe ALL=(ALL) NOPASSWD:ALL" "$(cat "$SUDOERS_DIR/john_doe")"
  assert_no_file "$SUDOERS_DIR/john.doe"
}
