# shellcheck shell=bash
# The spec runner itself (spec/run.sh): filters and fail-fast for a quick TDD loop.

write_sample_spec() {
  cat >"$SANDBOX/sample.spec.sh" <<'SPEC'
test_alpha_passes() { true; }
test_beta_fails() { fail "beta exploded"; }
test_gamma_passes() { true; }
SPEC
}

runner() { # outfile args...
  local out="$1"
  shift
  run_step "$out" "$REPO_DIR/spec/run.sh" "$@"
}

test_reports_failures_with_their_output_and_exits_nonzero() {
  write_sample_spec
  if runner out "$SANDBOX/sample.spec.sh"; then fail "expected a failing run"; fi
  assert_contains out "beta exploded"
  assert_contains out "2 passed, 1 failed"
}

test_filter_runs_only_matching_tests() {
  write_sample_spec
  runner out -k gamma "$SANDBOX/sample.spec.sh" || fail "expected the filtered run to pass"
  assert_contains out "test_gamma_passes"
  assert_not_contains out "test_alpha_passes"
  assert_not_contains out "test_beta_fails"
  assert_contains out "1 passed, 0 failed"
}

test_filter_is_a_regex() {
  write_sample_spec
  runner out -k 'alpha|gamma' "$SANDBOX/sample.spec.sh" || fail "expected the filtered run to pass"
  assert_contains out "2 passed, 0 failed"
}

test_filter_matching_nothing_fails() {
  write_sample_spec
  if runner out -k nothing-like-this "$SANDBOX/sample.spec.sh"; then fail "expected failure"; fi
  assert_contains out "no tests matched"
}

test_fail_fast_stops_at_first_failure() {
  write_sample_spec
  if runner out -x "$SANDBOX/sample.spec.sh"; then fail "expected a failing run"; fi
  assert_contains out "test_beta_fails"
  assert_not_contains out "test_gamma_passes"
  assert_contains out "1 passed, 1 failed"
}

test_unknown_option_fails_with_usage() {
  if runner out --bogus; then fail "expected failure"; fi
  assert_contains out "usage:"
}
