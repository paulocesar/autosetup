# shellcheck shell=bash
# Git pre-commit hook: commits are blocked while specs or lint are red.

HOOK() { printf '%s' "$REPO_DIR/.githooks/pre-commit"; }

test_pre_commit_hook_is_executable() {
  [[ -x "$(HOOK)" ]] || fail "expected an executable $(HOOK)"
}

test_pre_commit_hook_runs_the_check_and_propagates_failure() {
  # a fake repo whose spec/check.sh fails: the hook must fail too
  mkdir -p "$SANDBOX/repo/.githooks" "$SANDBOX/repo/spec"
  cp "$(HOOK)" "$SANDBOX/repo/.githooks/pre-commit"
  printf '#!/usr/bin/env bash\necho "check called with: $*"\nexit 1\n' >"$SANDBOX/repo/spec/check.sh"
  chmod +x "$SANDBOX/repo/spec/check.sh"
  if run_step out "$SANDBOX/repo/.githooks/pre-commit"; then fail "expected the hook to fail"; fi
  assert_contains out "check called with: -x"
  assert_contains out "commit blocked"
}

test_pre_commit_hook_passes_when_check_passes() {
  mkdir -p "$SANDBOX/repo/.githooks" "$SANDBOX/repo/spec"
  cp "$(HOOK)" "$SANDBOX/repo/.githooks/pre-commit"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$SANDBOX/repo/spec/check.sh"
  chmod +x "$SANDBOX/repo/spec/check.sh"
  run_step out "$SANDBOX/repo/.githooks/pre-commit" || fail "expected the hook to pass"
}
