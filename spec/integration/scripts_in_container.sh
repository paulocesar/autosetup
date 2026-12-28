#!/usr/bin/env bash
#
# Runs INSIDE a throwaway Debian container, as root (see spec/integration/run.sh).
# Sets the machine up with setup.sh (modern), then, as the user:
#   - toggles the editor with setup-vim.sh: experimental -> legacy -> modern, checking
#     the editor, `nvim` on PATH and every supported language after each switch;
#   - restores an edited config file with "setup-vim.sh modern config" (no sudo);
#   - removes the backups those switches left with setup-clean-backup.sh;
#   - installs nvm + the Node.js LTS release with setup-nodejs.sh, twice.
#
# Usage: scripts_in_container.sh   (the repo is mounted read-only at /src)
#
set -uo pipefail

U=dev
KEY=/root/id_test

failures=0
pass() { printf '\033[32mPASS\033[0m %s\n' "$1"; }
flunk() { printf '\033[31mFAIL\033[0m %s\n' "$1"; failures=$((failures + 1)); }
check() { # description command...
  local desc="$1"
  shift
  if "$@" >/tmp/check.out 2>&1; then pass "$desc"; else flunk "$desc"; sed 's/^/     | /' /tmp/check.out; fi
}
section() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
# shellcheck source=spec/integration/langs.sh
. "$(dirname "$0")/langs.sh"

# shellcheck source=/dev/null
. /etc/os-release
section "Debian ${VERSION_ID:-?}: setup-vim.sh and setup-nodejs.sh"

export DEBIAN_FRONTEND=noninteractive
if ! { apt-get update -q >/dev/null && apt-get install -y -q git openssh-client >/dev/null; }; then
  echo "could not prepare the container" >&2
  exit 2
fi
useradd -m -s /bin/bash "$U"
ssh-keygen -q -t ed25519 -N '' -C test -f "$KEY"
cp -a /src /opt/autosetup
home="$(getent passwd "$U" | cut -d: -f6)"

section "setup.sh (modern)"
if AUTHORIZED_KEYS_URL="file://$KEY.pub" /opt/autosetup/setup.sh "$U" test-gh-user modern >/tmp/setup.log 2>&1; then
  pass "setup.sh succeeds"
else
  flunk "setup.sh succeeds"
  cat /tmp/setup.log
fi

# as_dev CMD...: run as the user, the way they would from a login shell
as_dev() { (cd "$home" && runuser -u "$U" -- env HOME="$home" USER="$U" LOGNAME="$U" "$@"); }
editor() { update-alternatives --query editor | sed -n 's/^Value: //p'; }
user_nvim() { runuser -l "$U" -c 'command -v nvim'; }

# switch MODE: run setup-vim.sh MODE as the user (it re-runs itself with sudo)
switch() {
  section "setup-vim.sh $1"
  if as_dev /opt/autosetup/setup-vim.sh "$1" >"/tmp/vim-$1.log" 2>&1; then
    pass "setup-vim.sh $1 succeeds"
  else
    flunk "setup-vim.sh $1 succeeds"
    cat "/tmp/vim-$1.log"
  fi
  check "it re-ran itself with sudo" grep -q "Re-running with sudo" "/tmp/vim-$1.log"
  check "no warnings" bash -c "! grep -A5 'with warnings' /tmp/vim-$1.log"
}

switch experimental
check "editor is the upstream nvim" test "$(editor)" = /usr/local/bin/nvim
check "nvim on the user's PATH is the upstream one" test "$(user_nvim)" = /usr/local/bin/nvim
check_languages experimental

switch legacy
check "editor is vim.basic" test "$(editor)" = /usr/bin/vim.basic
check ".vimrc is the legacy vimrc" cmp /src/files/vim/vimrc "$home/.vimrc"
check "vim and vi run Vim, not Debian's Neovim (installed by setup.sh modern)" \
  test "$(readlink -f /usr/bin/vim) $(readlink -f /usr/bin/vi)" = "/usr/bin/vim.basic /usr/bin/vim.basic"
check "vim plugins installed (>= 14)" test "$(find "$home/.vim/plugged" -mindepth 1 -maxdepth 1 -type d | wc -l)" -ge 14
check_languages legacy

switch modern
check "editor is Debian's nvim" test "$(editor)" = /usr/bin/nvim
check "nvim on the user's PATH is Debian's again" test "$(user_nvim)" = /usr/bin/nvim
check "Debian's nvim is 0.10" bash -c "/usr/bin/nvim --version | head -1 | grep -q 'NVIM v0\.10'"
check "init.lua is the modern one" cmp /src/files/nvim/init.lua "$home/.config/nvim/init.lua"
check "nvim starts without errors" bash -c "cd $home && runuser -u $U -- nvim --headless \
  +'lua io.stdout:write(\"err=[\" .. vim.v.errmsg .. \"] cmds=\" .. vim.fn.exists(\":NERDTreeToggle\") .. vim.fn.exists(\":ALEGoToDefinition\") .. \"\\n\")' \
  +qa 2>&1 | tee /tmp/nvimcheck; grep -q 'err=\[\] cmds=22' /tmp/nvimcheck"
check_languages modern

section "setup-vim.sh modern (again)"
as_dev /opt/autosetup/setup-vim.sh modern >/tmp/vim-again.log 2>&1 || { flunk "rerun succeeds"; cat /tmp/vim-again.log; }
check "a second run changes nothing" bash -c '! grep -E "installed:|linked:|removed:|backed up" /tmp/vim-again.log'

section "setup-vim.sh modern config"
echo '-- local edit' >>"$home/.config/nvim/init.lua"
if as_dev /opt/autosetup/setup-vim.sh modern config >/tmp/vim-config.log 2>&1; then
  pass "setup-vim.sh modern config succeeds"
else
  flunk "setup-vim.sh modern config succeeds"
  cat /tmp/vim-config.log
fi
check "the edited file is restored" cmp /src/files/nvim/init.lua "$home/.config/nvim/init.lua"
check "the edit is backed up" bash -c "grep -q 'local edit' $home/.config/nvim/init.lua.bak.*"
check "it used no sudo and installed nothing" bash -c '! grep -E "sudo|Installing packages|installing plugins" /tmp/vim-config.log'
check "no warnings" bash -c '! grep "with warnings" /tmp/vim-config.log'
check "editor is still Debian's nvim" test "$(editor)" = /usr/bin/nvim
check "nvim starts without errors after it" bash -c "cd $home && runuser -u $U -- nvim --headless \
  +'lua io.stdout:write(\"err=[\" .. vim.v.errmsg .. \"]\\n\")' +qa 2>&1 | grep -q 'err=\[\]'"

section "setup-clean-backup.sh"
# backups the setup scripts make: <name>.bak.<YYYYmmddHHMMSS> in the managed places
backups() {
  find "$home" -maxdepth 1 \( -name '.tmux.conf.bak.*' -o -name '.vimrc.bak.*' \)
  find "$home/.config/nvim" "$home/.local/share/nvim/site" -name '*.bak.[0-9]*' 2>/dev/null
}
n="$(backups | wc -l)"
check "the editor switches left backups to clean ($n)" test "$n" -gt 0
as_dev /opt/autosetup/setup-clean-backup.sh --dry-run >/tmp/clean-dry.log 2>&1 || { flunk "dry run succeeds"; cat /tmp/clean-dry.log; }
check "a dry run removes nothing" test "$(backups | wc -l)" -eq "$n"
if as_dev /opt/autosetup/setup-clean-backup.sh >/tmp/clean.log 2>&1; then pass "clean succeeds"; else flunk "clean succeeds"; cat /tmp/clean.log; fi
check "no backups are left" test -z "$(backups)"
check "the live config is intact" cmp /src/files/nvim/init.lua "$home/.config/nvim/init.lua"
check "nvim still starts without errors" bash -c "cd $home && runuser -u $U -- nvim --headless \
  +'lua io.stdout:write(\"err=[\" .. vim.v.errmsg .. \"]\\n\")' +qa 2>&1 | grep -q 'err=\[\]'"
as_dev /opt/autosetup/setup-clean-backup.sh >/tmp/clean2.log 2>&1
check "a second run finds nothing" grep -q "no backups found" /tmp/clean2.log
check "refuses to run as root" bash -c '! /opt/autosetup/setup-clean-backup.sh'

section "setup-nodejs.sh"
if as_dev /opt/autosetup/setup-nodejs.sh >/tmp/node1.log 2>&1; then pass "first run succeeds"; else flunk "first run succeeds"; cat /tmp/node1.log; fi
if as_dev /opt/autosetup/setup-nodejs.sh >/tmp/node2.log 2>&1; then pass "second run succeeds"; else flunk "second run succeeds"; cat /tmp/node2.log; fi
check "second run changes nothing" bash -c '! grep -E "installed:|updated:" /tmp/node2.log'
check "refuses to run as root" bash -c '! /opt/autosetup/setup-nodejs.sh'
lts="$(runuser -l "$U" -c 'bash -ic "nvm version-remote --lts" 2>/dev/null' | tail -n 1)"
check "node in zsh (login shell) is the LTS release ($lts)" \
  bash -c "runuser -l $U -c 'zsh -ic \"node --version\"' 2>/dev/null | tail -n 1 | grep -qx '$lts'"
check "node in bash is the LTS release" \
  bash -c "runuser -l $U -c 'bash -ic \"node --version\"' 2>/dev/null | tail -n 1 | grep -qx '$lts'"
check "npm works" bash -c "runuser -l $U -c 'zsh -ic \"npm --version\"' 2>/dev/null | tail -n 1 | grep -Eq '^[0-9]+\.'"

section "ownership"
check "nothing in $home is owned by root" bash -c "test -z \"\$(find $home ! -user $U -print -quit)\""

echo
if [[ $failures -eq 0 ]]; then
  printf '\033[32mall checks passed\033[0m (setup-vim.sh, setup-clean-backup.sh, setup-nodejs.sh)\n'
else
  printf '\033[31m%d check(s) failed\033[0m (setup-vim.sh, setup-clean-backup.sh, setup-nodejs.sh)\n' "$failures"
  exit 1
fi
