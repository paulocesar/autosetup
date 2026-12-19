#!/usr/bin/env bash
#
# Run the unit specs.
#
#   spec/run.sh [-k REGEX] [-x] [spec files...]
#
#   -k REGEX  run only tests whose name matches REGEX (grep -E), e.g. -k 'ssh|sudo'
#   -x        stop at the first failing test
#   files     default: every spec/unit/*.spec.sh
#
# Each test_* function runs in its own bash process and sandbox; no root,
# no network, nothing outside the sandbox is changed.
#
set -uo pipefail

SPEC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { echo "usage: $0 [-k REGEX] [-x] [spec files...]"; }

filter="" fail_fast=0
while getopts ":k:xh" opt; do
  case $opt in
    k) filter=$OPTARG ;;
    x) fail_fast=1 ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))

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

# tests run from inside their sandbox, so spec files need absolute paths
for i in "${!files[@]}"; do
  [[ -f ${files[i]} ]] || { echo "no such spec file: ${files[i]}" >&2; exit 2; }
  files[i]="$(cd "$(dirname "${files[i]}")" && pwd)/$(basename "${files[i]}")"
done

# list_tests FILE: test_* functions the file really defines, in definition order
# (text inside heredocs that only looks like a test is ignored)
list_tests() {
  local defined
  defined="$(bash -c 'source "$1" >/dev/null 2>&1; declare -F' _ "$1" | awk '{print $3}')"
  grep -oE '^test_[A-Za-z0-9_]+\(\)' "$1" | tr -d '()' | while read -r t; do
    grep -qx "$t" <<<"$defined" && echo "$t"
  done
  return 0
}

passed=0 failed=0
failures=()

for file in "${files[@]}"; do
  name="$(basename "$file" .spec.sh)"
  mapfile -t tests < <(list_tests "$file")
  for t in "${tests[@]}"; do
    [[ -z $filter ]] || grep -qE -- "$filter" <<<"$t" || continue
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
    [[ $fail_fast -eq 1 && $failed -gt 0 ]] && break 2
  done
done

if [[ $((passed + failed)) -eq 0 ]]; then
  if [[ -n $filter ]]; then echo "no tests matched -k $filter" >&2; else echo "no tests matched" >&2; fi
  exit 1
fi

echo
echo "$passed passed, $failed failed"
if [[ $failed -gt 0 ]]; then
  printf '  - %s\n' "${failures[@]}"
  exit 1
fi
