# shellcheck shell=bash
# SC2016: the fake shellcheck body is single-quoted on purpose.
# shellcheck disable=SC2016
# spec/check.sh: the pre-commit gate (shellcheck + unit specs).

# keep the nested spec run tiny: one fast test
ONE_TEST=(-k '^test_default_mode_is_modern$')

check() { # outfile args...
  local out="$1"
  shift
  run_step "$out" "$REPO_DIR/spec/check.sh" "$@"
}

fake_shellcheck() { # exit-status
  printf '#!/usr/bin/env bash\necho "shellcheck $*" >>"$SANDBOX/calls.log"\nexit %s\n' "$1" >"$SANDBOX/bin/fake-shellcheck"
  chmod +x "$SANDBOX/bin/fake-shellcheck"
  export SHELLCHECK="$SANDBOX/bin/fake-shellcheck"
}

test_passes_when_lint_and_specs_pass() {
  fake_shellcheck 0
  check out "${ONE_TEST[@]}" || { cat out; fail "expected check to pass"; }
  assert_called '^shellcheck .*setup\.sh'
  assert_contains out "1 passed, 0 failed"
}

test_lints_setup_and_every_spec_script() {
  fake_shellcheck 0
  check out "${ONE_TEST[@]}" || fail "expected check to pass"
  assert_called '^shellcheck .*setup-vim\.sh'
  assert_called '^shellcheck .*setup-nodejs\.sh'
  assert_called '^shellcheck .*setup-clean-backup\.sh'
  assert_called '^shellcheck .*spec/lib\.sh'
  assert_called '^shellcheck .*spec/unit/[a-z]+\.spec\.sh'
  assert_called '^shellcheck .*spec/integration/in_container\.sh'
}

test_lint_failure_fails_before_running_specs() {
  fake_shellcheck 1
  if check out "${ONE_TEST[@]}"; then fail "expected lint failure to fail the check"; fi
  assert_not_contains out "passed,"
}

test_spec_failure_fails_the_check() {
  fake_shellcheck 0
  if check out -k 'no-such-test-anywhere'; then fail "expected the check to fail"; fi
}

test_missing_shellcheck_is_a_warning_locally() {
  export SHELLCHECK=/nonexistent/shellcheck CI=""
  check out "${ONE_TEST[@]}" || { cat out; fail "expected check to pass without shellcheck"; }
  assert_contains out "shellcheck not installed"
  assert_contains out "1 passed, 0 failed"
}

test_missing_shellcheck_fails_in_ci() {
  export SHELLCHECK=/nonexistent/shellcheck CI=true
  if check out "${ONE_TEST[@]}"; then fail "expected CI to require shellcheck"; fi
  assert_contains out "shellcheck not installed"
}
