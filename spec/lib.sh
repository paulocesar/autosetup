# shellcheck shell=bash
# SC2016: stub bodies are single-quoted on purpose (they expand when the stub runs).
# SC2034: variables set here are read by the sourced setup.sh.
# SC2317/SC2329 (newer shellcheck): has_systemd is called by setup.sh.
# shellcheck disable=SC2016,SC2034,SC2317,SC2329
#
# Spec helpers: sandbox, command stubs and assertions.
#
# Each test runs in its own bash process with a fresh sandbox directory:
#   $SANDBOX/home      the target user's home (also $HOME)
#   $SANDBOX/bin       stub commands, first on PATH
#   $SANDBOX/etc, run  stand-ins for /etc/ssh, /etc/sudoers.d, /run/sshd
#   $SANDBOX/fixtures  downloaded files served by the curl stub
#   $SANDBOX/calls.log one line per stub call: "<command> <args...>"
#
# Nothing here needs root or the network, and the runner refuses to run as root,
# so a missing stub can't change the real system.

SPEC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SPEC_DIR")"

# ---------------------------------------------------------------------------
# assertions
# ---------------------------------------------------------------------------

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

assert_eq() { # expected actual [message]
  [[ "$1" == "$2" ]] || fail "${3:-values differ}: expected '$1', got '$2'"
}

assert_file() { [[ -f "$1" ]] || fail "expected file $1"; }
assert_dir() { [[ -d "$1" ]] || fail "expected directory $1"; }
assert_no_file() { [[ ! -e "$1" ]] || fail "expected $1 not to exist"; }

assert_contains() { # file text
  grep -qF -- "$2" "$1" || { cat "$1" >&2; fail "expected $1 to contain '$2'"; }
}

assert_not_contains() { # file text
  if grep -qF -- "$2" "$1"; then
    cat "$1" >&2
    fail "expected $1 not to contain '$2'"
  fi
}

assert_same_file() { cmp -s "$1" "$2" || fail "expected $2 to equal $1"; }

assert_mode() { # file mode
  local actual
  actual="$(stat -c '%a' "$1")"
  [[ "$actual" == "$2" ]] || fail "expected mode $2 on $1, got $actual"
}

assert_called() { # pattern (grep -E on calls.log)
  grep -qE -- "$1" "$SANDBOX/calls.log" 2>/dev/null ||
    { cat "$SANDBOX/calls.log" >&2 2>/dev/null; fail "expected a call matching /$1/"; }
}

assert_not_called() { # pattern
  if grep -qE -- "$1" "$SANDBOX/calls.log" 2>/dev/null; then
    cat "$SANDBOX/calls.log" >&2
    fail "expected no call matching /$1/"
  fi
}

# run_step OUTFILE cmd...: run a step in a subshell (so `die` can't end the test),
# saving its output. Returns the step's exit status.
run_step() {
  local out="$1"
  shift
  local status=0
  ( "$@" ) >"$out" 2>&1 || status=$?
  return "$status"
}

# ---------------------------------------------------------------------------
# stubs
# ---------------------------------------------------------------------------

_stub() { # name body
  {
    printf '#!/usr/bin/env bash\n'
    printf 'echo "%s $*" >>"$SANDBOX/calls.log"\n' "$1"
    printf '%s\n' "$2"
  } >"$SANDBOX/bin/$1"
  chmod +x "$SANDBOX/bin/$1"
}

_write_stubs() {
  # package manager, services, accounts: record only
  _stub apt-get 'exit 0'
  _stub systemctl 'exit 0'
  _stub chsh 'exit 0'
  _stub update-alternatives 'exit 0'

  # runuser -u USER -- CMD...: run CMD as the current (non-root) user
  _stub runuser 'while [[ $# -gt 0 && $1 != -- ]]; do shift; done; shift; exec "$@"'

  # install: drop -o/-g (needs root), keep everything else
  _stub install 'a=(); while (($#)); do case $1 in -o|-g) shift 2;; *) a+=("$1"); shift;; esac; done
exec /usr/bin/install "${a[@]}"'

  # sshd: behaviour set by STUB_SSHD_OLD (OpenSSH < 8.7), STUB_SSHD_NO_INCLUDE (OpenSSH < 8.2:
  # "Include" is a bad option), STUB_SSHD_T_FAIL, STUB_SSHD_PASSWORD. -t checks $STUB_SSHD_CONFIG.
  _stub sshd 'no_include() { # file
  [[ ${STUB_SSHD_NO_INCLUDE:-0} == 1 ]] && grep -qi "^[[:space:]]*Include" "$1" &&
    { echo "$1: line 1: Bad configuration option: Include" >&2; return 0; }
  return 1
}
case "$*" in
  "-t -o KbdInteractiveAuthentication=no") [[ ${STUB_SSHD_OLD:-0} == 1 ]] && exit 255; exit 0 ;;
  "-t -f "*) no_include "$3" && exit 255; exit 0 ;;
  -t)
    no_include "$STUB_SSHD_CONFIG" && exit 255
    [[ ${STUB_SSHD_T_FAIL:-0} == 1 ]] && { echo "sshd: bad config" >&2; exit 255; }
    exit 0 ;;
  -T) echo "passwordauthentication ${STUB_SSHD_PASSWORD:-no}" ;;
esac'

  # curl: serve fixtures by URL. STUB_CURL_FAIL=<kind> (keys, plug, omz, nvim, treesitter,
  # lumen) makes that download fail;
  # with STUB_CURL_PARTIAL=1 it first writes a cut-off file (like a reset connection).
  # STUB_CURL_TRUNCATE=<kind> "succeeds" (exit 0) but delivers only part of the file.
  _stub curl 'out="" url=""
while (($#)); do case $1 in -o) out=$2; shift 2;; http*|file:*) url=$1; shift;; *) shift;; esac; done
case $url in
  *.keys) kind=keys ;;
  */plug.vim) kind=plug ;;
  */nvm-sh/nvm/*/install.sh) kind=nvm ;;
  */install.sh) kind=omz ;;
  */nvim-linux-*.tar.gz) kind=nvim ;;
  */tree-sitter-linux-*.gz) kind=treesitter ;;
  */lumen-*-unknown-linux-gnu.tar.gz) kind=lumen ;;
  *) echo "curl stub: unexpected URL $url" >&2; exit 2 ;;
esac
src="$SANDBOX/fixtures/$kind"
if [[ ${STUB_CURL_FAIL:-} == "$kind" ]]; then
  [[ ${STUB_CURL_PARTIAL:-0} == 1 && -n $out ]] && head -c 200 "$src" >"$out"
  echo "curl: (56) Recv failure: Connection reset by peer" >&2
  exit 56
fi
if [[ ${STUB_CURL_TRUNCATE:-} == "$kind" ]]; then
  if [[ -n $out ]]; then head -c 200 "$src" >"$out"; else head -c 200 "$src"; fi
  exit 0
fi
if [[ -n $out ]]; then cp "$src" "$out"; else cat "$src"; fi'

  # git clone URL DEST: create DEST/.git instead of cloning
  _stub git 'if [[ $1 == clone ]]; then mkdir -p "${!#}/.git"; fi'

  # editors: record the plugin-install call; STUB_EDITOR_EXIT makes it fail
  _stub nvim 'exit "${STUB_EDITOR_EXIT:-0}"'
  _stub vim 'exit "${STUB_EDITOR_EXIT:-0}"'
  _stub vim.basic 'exit "${STUB_EDITOR_EXIT:-0}"'
  _stub zsh 'exit 0'

  # user database
  _stub getent '[[ $1 == passwd && $2 == "${STUB_USER:-tester}" ]] || exit 2
echo "$2:x:1000:1000::$SANDBOX/home:${STUB_SHELL:-/bin/bash}"'
  _stub id '[[ $1 == -gn ]] && { echo testgrp; exit 0; }; exec /usr/bin/id "$@"'

  # guard stubs: setup.sh must never call these; calling one fails the test
  local f
  for f in sudo su useradd usermod userdel passwd reboot shutdown mount; do
    _stub "$f" 'echo "FORBIDDEN command called: $(basename "$0") $*" >&2; exit 99'
  done
}

_write_fixtures() {
  local fx="$SANDBOX/fixtures"
  # two real public keys
  ssh-keygen -q -t ed25519 -N '' -C key1 -f "$SANDBOX/key1"
  ssh-keygen -q -t ed25519 -N '' -C key2 -f "$SANDBOX/key2"
  # GitHub serves keys without comments
  cut -d' ' -f1,2 "$SANDBOX/key1.pub" "$SANDBOX/key2.pub" >"$fx/keys"

  # a complete plug.vim ends with this line (setup.sh checks for it)
  {
    printf '" fake vim-plug\nfunction! plug#begin(...)\nendfunction\n'
    head -c 4000 /dev/zero | tr '\0' '"'
    printf '\nlet &cpo = s:cpo_save\nunlet s:cpo_save\n'
  } >"$fx/plug"

  # Oh My Zsh installer: records how it was called and creates ~/.oh-my-zsh
  cat >"$fx/omz" <<'OMZ'
mkdir -p "$HOME/.oh-my-zsh"
echo "RUNZSH=$RUNZSH CHSH=$CHSH args=$*" >"$HOME/.omz-installer-called"
echo 'export ZSH="$HOME/.oh-my-zsh"' >"$HOME/.zshrc"
OMZ

  # upstream release archives (experimental mode). Their binaries log their calls like
  # stubs do, as opt-<name>, so specs can tell them from the Debian-package stubs.
  local rel="$SANDBOX/release"
  fake_bin() { # path name
    mkdir -p "$(dirname "$1")"
    printf '#!/usr/bin/env bash\necho "opt-%s $*" >>"$SANDBOX/calls.log"\nexit "${STUB_EDITOR_EXIT:-0}"\n' "$2" >"$1"
    chmod +x "$1"
  }
  fake_bin "$rel/nvim/nvim-linux-x86_64/bin/nvim" nvim
  tar -czf "$fx/nvim" -C "$rel/nvim" nvim-linux-x86_64
  fake_bin "$rel/tree-sitter" tree-sitter
  gzip -c "$rel/tree-sitter" >"$fx/treesitter"
  fake_bin "$rel/lumen/lumen" lumen
  tar -czf "$fx/lumen" -C "$rel/lumen" lumen
}

# nvm installer (setup-nodejs.sh): like the real one, it refuses a $NVM_DIR that
# does not exist and honours PROFILE=/dev/null. Its nvm function logs its calls;
# `nvm --version` prints $STUB_NVM_VERSION and STUB_NVM_EXIT makes nvm fail.
_write_nvm_fixture() {
  cat >"$SANDBOX/fixtures/nvm" <<'NVM'
[ -d "$NVM_DIR" ] || { echo "You have \$NVM_DIR set to \"$NVM_DIR\", but that directory does not exist." >&2; exit 1; }
echo "PROFILE=$PROFILE NVM_DIR=$NVM_DIR" >"$HOME/.nvm-installer-called"
[ "$PROFILE" = /dev/null ] || echo 'export NVM_DIR=installer-edit' >>"$HOME/.bashrc"
cat >"$NVM_DIR/nvm.sh" <<'EOS'
nvm() {
  echo "nvm $*" >>"$SANDBOX/calls.log"
  [ "$1" = --version ] && echo "$STUB_NVM_VERSION"
  return "${STUB_NVM_EXIT:-0}"
}
EOS
NVM
}

# sha256 of a fixture (the pinned checksums in setup.sh are replaced with these)
fixture_sha256() { sha256sum "$SANDBOX/fixtures/$1" | cut -d' ' -f1; }

# ---------------------------------------------------------------------------
# sandbox
# ---------------------------------------------------------------------------

# spec_run_test SANDBOX SPEC_FILE TEST_NAME: run one test (called by run.sh).
spec_run_test() {
  SANDBOX="$1"
  local spec_file="$2" test_name="$3"
  export SANDBOX
  export STUB_SSHD_CONFIG="$SANDBOX/etc/ssh/sshd_config"

  mkdir -p "$SANDBOX"/{home,bin,fixtures,tmp,etc/ssh/sshd_config.d,etc/sudoers.d,run/sshd}
  : >"$SANDBOX/calls.log"
  export HOME="$SANDBOX/home" TMPDIR="$SANDBOX/tmp"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state" XDG_CACHE_HOME="$HOME/.cache"
  export PATH="$SANDBOX/bin:$PATH:/usr/sbin:/sbin"
  _write_stubs
  _write_fixtures
  _write_nvm_fixture

  # the sandbox is a Debian 13 machine, whatever the host is (CI runs on Ubuntu)
  printf 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"\nID=debian\nVERSION_ID="13"\n' >"$SANDBOX/etc/os-release"

  # a current Debian sshd_config already includes the drop-in directory
  printf 'Include /etc/ssh/sshd_config.d/*.conf\nUsePAM yes\n' >"$SANDBOX/etc/ssh/sshd_config"

  cd "$SANDBOX"
  set -euo pipefail
  # shellcheck source=/dev/null
  source "$REPO_DIR/setup.sh"
  # the separate scripts (they only run their main when executed, too)
  local script
  for script in setup-vim.sh setup-nodejs.sh setup-clean-backup.sh; do
    # shellcheck source=/dev/null
    [[ -f "$REPO_DIR/$script" ]] && source "$REPO_DIR/$script"
  done

  # point setup.sh at the sandbox
  TARGET_USER=tester
  TARGET_GROUP=testgrp
  TARGET_HOME="$HOME"
  TIMESTAMP=20990101000000
  SSHD_CONFIG="$SANDBOX/etc/ssh/sshd_config"
  SSHD_DROPIN="$SANDBOX/etc/ssh/sshd_config.d/00-autosetup.conf"
  SSHD_PRIVSEP_DIR="$SANDBOX/run/sshd"
  SUDOERS_DIR="$SANDBOX/etc/sudoers.d"
  OS_RELEASE="$SANDBOX/etc/os-release"
  OPT_DIR="$SANDBOX/opt"
  LOCAL_BIN="$SANDBOX/usr/local/bin"
  DEBIAN_NVIM="$SANDBOX/bin/nvim"
  VIM_BASIC="$SANDBOX/bin/vim.basic"
  MACHINE_ARCH=x86_64
  local arch
  for arch in x86_64 aarch64; do
    NVIM_SHA256["$arch"]="$(fixture_sha256 nvim)"
    TREE_SITTER_SHA256["$arch"]="$(fixture_sha256 treesitter)"
    LUMEN_SHA256["$arch"]="$(fixture_sha256 lumen)"
  done
  NVM_INSTALL_SHA256="$(fixture_sha256 nvm)"
  export STUB_NVM_VERSION="${NVM_VERSION#v}"   # the installed nvm is the pinned one
  has_systemd() { true; }

  # shellcheck source=/dev/null
  source "$spec_file"
  "$test_name"
}
