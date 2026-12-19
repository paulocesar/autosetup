#!/usr/bin/env bash
#
# End-to-end specs: run setup.sh for real inside throwaway Debian containers.
# Nothing runs on this machine except the container engine; each container is
# removed afterwards (--rm). Needs Docker or Podman and network access.
#
# Usage:
#   spec/integration/run.sh                     # all targets below
#   spec/integration/run.sh debian:11 legacy    # one target (modern|legacy|experimental|scripts)
#
# "scripts" runs scripts_in_container.sh (setup-vim.sh, setup-nodejs.sh) instead of
# in_container.sh.
#
# CONTAINER_ENGINE=podman picks the engine (default: docker, else podman).
#
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

TARGETS=(
  "debian:13 modern"
  "debian:13 experimental"   # upstream Neovim, tree-sitter CLI, lumen
  "debian:11 legacy"   # OpenSSH 8.4: ChallengeResponseAuthentication path
  "debian:10 legacy"   # sshd_config without Include; archived apt sources
  "debian:13 scripts"  # setup-vim.sh toggling, setup-clean-backup.sh, setup-nodejs.sh
)

engine="${CONTAINER_ENGINE:-}"
if [[ -z $engine ]]; then
  engine="$(command -v docker || command -v podman || true)"
fi
[[ -n $engine ]] || { echo "needs docker or podman (or set CONTAINER_ENGINE)" >&2; exit 1; }

if [[ $# -eq 2 ]]; then
  TARGETS=("$1 $2")
elif [[ $# -ne 0 ]]; then
  echo "usage: $0 [image modern|legacy|experimental|scripts]" >&2
  exit 1
fi

failed=()
for target in "${TARGETS[@]}"; do
  read -r image mode <<<"$target"
  printf '\n\033[1;34m######## %s (%s)\033[0m\n' "$image" "$mode"
  if [[ $mode == scripts ]]; then
    cmd=(bash /src/spec/integration/scripts_in_container.sh)
  else
    cmd=(bash /src/spec/integration/in_container.sh "$mode")
  fi
  if ! "$engine" run --rm -v "$REPO_DIR:/src:ro" "$image" "${cmd[@]}"; then
    failed+=("$target")
  fi
done

echo
if [[ ${#failed[@]} -gt 0 ]]; then
  printf 'failed:\n'
  printf '  - %s\n' "${failed[@]}"
  exit 1
fi
echo "all integration targets passed"
