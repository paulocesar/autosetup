# shellcheck shell=bash
# SC2034: variables set here are read by the sourced setup.sh.
# shellcheck disable=SC2034
# Command line: setup.sh <user> <github-user> [modern|legacy|experimental]

test_default_mode_is_modern() {
  parse_args alice alice-gh
  assert_eq modern "$MODE"
}

test_user_and_github_user_come_from_the_arguments() {
  parse_args alice alice-gh
  assert_eq alice "$TARGET_USER" "local user"
  assert_eq alice-gh "$GITHUB_USER" "GitHub user"
}

test_third_argument_modern_selects_modern() {
  parse_args alice alice-gh modern
  assert_eq modern "$MODE"
}

test_third_argument_legacy_selects_legacy() {
  parse_args alice alice-gh legacy
  assert_eq legacy "$MODE"
}

test_third_argument_experimental_selects_experimental() {
  parse_args alice alice-gh experimental
  assert_eq experimental "$MODE"
}

test_no_arguments_fail_with_usage() {
  if run_step out parse_args; then fail "expected missing arguments to fail"; fi
  assert_contains out "Usage:"
  assert_contains out "<user> <github-user>"
}

test_missing_github_user_fails() {
  if run_step out parse_args alice; then fail "expected a missing GitHub user to fail"; fi
  assert_contains out "missing GitHub user"
}

test_mode_alone_is_not_accepted_as_a_user() {
  # the old form ./setup.sh legacy must not silently configure a user named "legacy"
  if run_step out parse_args legacy; then fail "expected ./setup.sh legacy to fail"; fi
  assert_contains out "Usage:"
}

test_unknown_mode_fails_with_usage() {
  if run_step out parse_args alice alice-gh bogus; then fail "expected an unknown mode to fail"; fi
  assert_contains out "unknown mode: bogus"
  assert_contains out "Usage:"
}

test_too_many_arguments_fail() {
  if run_step out parse_args alice alice-gh legacy extra; then fail "expected four arguments to fail"; fi
  assert_contains out "too many arguments"
}

test_help_prints_usage_and_succeeds() {
  run_step out parse_args --help || fail "--help should exit 0"
  assert_contains out "<user> <github-user> [modern|legacy|experimental]"
  assert_contains out "experimental"
}

test_invalid_github_username_fails() {
  local bad
  for bad in 'a/b' 'a b' '-leading' 'trailing-' 'x;y' '../etc'; do
    if run_step out parse_args alice "$bad"; then fail "expected GitHub user '$bad' to be rejected"; fi
    assert_contains out "invalid GitHub username"
  done
}

test_valid_github_usernames_are_accepted() {
  local good
  for good in paulocesar Alice-B a 0x1 a-b-c; do
    run_step out parse_args alice "$good" || { cat out; fail "expected GitHub user '$good' to be accepted"; }
  done
}

test_refuses_to_run_without_root() {
  if run_step out bash "$REPO_DIR/setup.sh" alice alice-gh; then fail "expected non-root run to fail"; fi
  assert_contains out "run as root"
  assert_not_called '^apt-get'
}

test_bad_arguments_fail_before_the_root_check() {
  # usage errors should be reported even when not root
  if run_step out bash "$REPO_DIR/setup.sh"; then fail "expected failure"; fi
  assert_contains out "Usage:"
  assert_not_contains out "run as root"
}
