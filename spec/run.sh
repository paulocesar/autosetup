#!/usr/bin/env bash
#
# Run the unit specs: spec/run.sh [spec files...]
# (default: every spec/unit/*.spec.sh)
#
# Each test_* function runs in its own bash process and sandbox; no root,
# no network, nothing outside the sandbox is changed.
#
set -uo pipefail

SPEC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ $EUID -eq 0 ]]; then
  echo "refusing to run specs as root: as a normal user, a missed stub cannot change the system" >&2
  exit 1
fi
for tool in ssh-keygen awk cmp stat; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 1; }
done
if ! command -v visudo >/dev/null && [[ ! -x /usr/sbin/visudo ]]; then
  echo "missing required tool: visudo (apt install sudo)" >&2
  exit 1
fi

if [[ $# -gt 0 ]]; then files=("$@"); else files=("$SPEC_DIR"/unit/*.spec.sh); fi

passed=0 failed=0
failures=()

for file in "${files[@]}"; do
  name="$(basename "$file" .spec.sh)"
  # list test_* functions in definition order
  mapfile -t tests < <(grep -oE '^test_[A-Za-z0-9_]+\(\)' "$file" | tr -d '()')
  for t in "${tests[@]}"; do
    sandbox="$(mktemp -d "${TMPDIR:-/tmp}/autosetup-spec.XXXXXX")"
    log="$sandbox.log"
    if bash -c 'source "$1"; spec_run_test "$2" "$3" "$4"' _ \
      "$SPEC_DIR/lib.sh" "$sandbox" "$file" "$t" >"$log" 2>&1; then
      printf '\033[32mok\033[0m      %s: %s\n' "$name" "$t"
      passed=$((passed + 1))
    else
      printf '\033[31mnot ok\033[0m  %s: %s\n' "$name" "$t"
      sed 's/^/          | /' "$log"
      failed=$((failed + 1))
      failures+=("$name: $t")
    fi
    # remove only what this run created
    case "$sandbox" in
      */autosetup-spec.*) rm -rf -- "$sandbox" "$log" ;;
    esac
  done
done

echo
echo "$passed passed, $failed failed"
if [[ $failed -gt 0 ]]; then
  printf '  - %s\n' "${failures[@]}"
  exit 1
fi
