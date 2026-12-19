#!/usr/bin/env bash
#
# The gate before every commit: shellcheck, then the unit specs.
# Used by the pre-commit hook (.githooks/pre-commit) and by CI.
#
#   spec/check.sh [spec/run.sh options...]    e.g. spec/check.sh -x
#
# Without shellcheck installed it only warns locally, but fails in CI (CI=true).
#
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELLCHECK="${SHELLCHECK:-shellcheck}"

cd "$REPO_DIR" || exit 1

scripts=(setup.sh setup-vim.sh setup-nodejs.sh setup-clean-backup.sh spec/*.sh spec/unit/*.sh spec/integration/*.sh)

if command -v "$SHELLCHECK" >/dev/null; then
  echo "==> shellcheck"
  "$SHELLCHECK" -x "${scripts[@]}" || { echo "shellcheck failed" >&2; exit 1; }
elif [[ -n ${CI:-} ]]; then
  echo "shellcheck not installed (required in CI)" >&2
  exit 1
else
  echo "!! shellcheck not installed, skipping lint (apt install shellcheck)" >&2
fi

echo "==> unit specs"
exec "$REPO_DIR/spec/run.sh" "$@"
