# shellcheck shell=bash
# Command-line modes: setup.sh [modern|legacy]

test_default_mode_is_modern() {
  parse_args
  assert_eq modern "$MODE"
}

test_modern_argument_selects_modern() {
  parse_args modern
  assert_eq modern "$MODE"
}

test_legacy_argument_selects_legacy() {
  parse_args legacy
  assert_eq legacy "$MODE"
}

test_unknown_argument_fails_with_usage() {
  if run_step out parse_args bogus; then fail "expected parse_args bogus to fail"; fi
  assert_contains out "unknown option: bogus"
  assert_contains out "Usage:"
}

test_too_many_arguments_fail() {
  if run_step out parse_args legacy extra; then fail "expected two arguments to fail"; fi
  assert_contains out "too many arguments"
}

test_help_prints_usage_and_succeeds() {
  run_step out parse_args --help || fail "--help should exit 0"
  assert_contains out "modern"
  assert_contains out "legacy"
}

test_refuses_to_run_without_root() {
  if run_step out bash "$REPO_DIR/setup.sh"; then fail "expected non-root run to fail"; fi
  assert_contains out "run as root"
  assert_not_called '^apt-get'
}
