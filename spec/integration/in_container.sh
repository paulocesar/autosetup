#!/usr/bin/env bash
#
# Runs INSIDE a throwaway Debian container, as root (see spec/integration/run.sh).
# Installs with setup.sh twice, then checks the result for real: sudo, an actual
# SSH login with a key, password login refused, shells, editor, ownership.
#
# Usage: in_container.sh [modern|legacy|experimental]   (the repo is mounted read-only at /src)
#
set -uo pipefail

MODE="${1:-modern}"
U=dev                      # test user
PORT=2222                  # test sshd port
KEY=/root/id_test          # test key; served to setup.sh as a file:// URL
SSH_OPTS=(-p "$PORT" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5)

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
section "Debian ${VERSION_ID:-?} (${VERSION_CODENAME:-?}), mode: $MODE"

# --- prepare a "fresh machine" ---------------------------------------------

# Releases past end of life live on archive.debian.org (their Release files are
# past Valid-Until, so apt must not reject them as expired)
case ${VERSION_CODENAME:-} in
  buster) security="buster/updates" ;;
  bullseye) security="bullseye-security" ;;
  *) security="" ;;
esac
if [[ -n $security ]]; then
  printf 'deb http://archive.debian.org/debian %s main\ndeb http://archive.debian.org/debian-security %s main\n' \
    "$VERSION_CODENAME" "$security" >/etc/apt/sources.list
  rm -f /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources
  echo 'Acquire::Check-Valid-Until "false";' >/etc/apt/apt.conf.d/99archive
fi

export DEBIAN_FRONTEND=noninteractive
# what the README one-liner installs, plus ssh-keygen/ssh for this test
if ! { apt-get update -q >/dev/null && apt-get install -y -q git openssh-client >/dev/null; }; then
  echo "could not prepare the container" >&2
  exit 2
fi

useradd -m -s /bin/bash "$U"
echo "$U:not-a-secret" | chpasswd            # a password exists, so we can check it is refused
ssh-keygen -q -t ed25519 -N '' -C test -f "$KEY"
cp -a /src /opt/autosetup                     # stands in for the git clone

run_setup() { # log
  # the GitHub user is unused: AUTHORIZED_KEYS_URL serves the generated test key
  AUTHORIZED_KEYS_URL="file://$KEY.pub" /opt/autosetup/setup.sh "$U" test-gh-user "$MODE" >"$1" 2>&1
}

# --- install, twice ----------------------------------------------------------

section "setup.sh (first run)"
if run_setup /tmp/run1.log; then pass "first run succeeds"; else flunk "first run succeeds"; fi
tail -n 25 /tmp/run1.log | sed 's/^/     | /'

section "setup.sh (second run)"
if run_setup /tmp/run2.log; then pass "second run succeeds"; else flunk "second run succeeds"; cat /tmp/run2.log; fi
check "second run changes nothing" bash -c '! grep -E "installed:|updated:|linked:|backed up|added .Include|replacing" /tmp/run2.log'

# --- checks --------------------------------------------------------------------

section "sudo"
check "$U can sudo without a password" runuser -u "$U" -- sudo -n true
check "sudoers rule has mode 440" test "$(stat -c %a /etc/sudoers.d/$U)" = 440

section "ssh"
home="$(getent passwd "$U" | cut -d: -f6)"
check "authorized_keys has the key" grep -qF "$(cut -d' ' -f2 "$KEY.pub")" "$home/.ssh/authorized_keys"
check "authorized_keys mode 600, ~/.ssh mode 700" \
  test "$(stat -c %a "$home/.ssh/authorized_keys") $(stat -c %a "$home/.ssh")" = "600 700"
check "sshd: password login off" bash -c 'sshd -T | grep -qx "passwordauthentication no"'
check "sshd: keyboard-interactive off" bash -c 'sshd -T | grep -Eqx "(kbdinteractive|challengeresponse)authentication no"'
check "sshd: public keys on" bash -c 'sshd -T | grep -qx "pubkeyauthentication yes"'

ssh-keygen -A >/dev/null
mkdir -p /run/sshd
/usr/sbin/sshd -p "$PORT"
sleep 1
check "key login works and the login shell is zsh" \
  bash -c "ssh ${SSH_OPTS[*]} -i $KEY $U@127.0.0.1 'echo \$SHELL' | grep -q zsh"
check "password login is refused (server offers publickey only)" bash -c "
  out=\$(ssh ${SSH_OPTS[*]} -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive \
    $U@127.0.0.1 true 2>&1) && exit 1
  echo \"\$out\"; grep -q 'Permission denied (publickey)' <<<\"\$out\""

section "shell, tmux"
check "login shell is zsh" bash -c "getent passwd $U | cut -d: -f7 | grep -q zsh"
check "Oh My Zsh installed" test -d "$home/.oh-my-zsh"
check "tmux config installed" cmp /src/files/tmux/.tmux.conf "$home/.tmux.conf"
check "TPM installed" test -d "$home/.tmux/plugins/tpm/.git"
check "tmuxinator installed" command -v tmuxinator

section "editor"
editor="$(update-alternatives --query editor | sed -n 's/^Value: //p')"
if [[ $MODE == legacy ]]; then
  check "editor is vim.basic" test "$editor" = /usr/bin/vim.basic
  check ".vimrc is the legacy vimrc" cmp /src/files/vim/vimrc "$home/.vimrc"
  check "vim plugins installed (>= 14)" test "$(find "$home/.vim/plugged" -mindepth 1 -maxdepth 1 -type d | wc -l)" -ge 14
  check "vim starts without errors and plugins load" bash -c "cd $home && runuser -u $U -- vim -E -s -i NONE -u $home/.vimrc \
    +'redir! > /tmp/vimcheck' +'echo exists(\":NERDTreeToggle\") exists(\":ALEGoToDefinition\") exists(\":CtrlP\")' \
    +'messages' +'redir END' +qa; cat /tmp/vimcheck; grep -q '2 2 2' /tmp/vimcheck && ! grep -qE 'E[0-9]+:' /tmp/vimcheck"
elif [[ $MODE == experimental ]]; then
  check "editor is the upstream nvim" test "$editor" = /usr/local/bin/nvim
  check "upstream nvim runs (v0.12+)" bash -c "/usr/local/bin/nvim --version | head -1 | grep -E 'NVIM v0\.(1[2-9]|[2-9][0-9])'"
  check "Debian's neovim is not installed" bash -c "! dpkg -s neovim >/dev/null 2>&1"
  check "tree-sitter CLI runs" /usr/local/bin/tree-sitter --version
  check "lumen runs" /usr/local/bin/lumen --version
  check "init.lua installed" cmp /src/files/nvim-experimental/init.lua "$home/.config/nvim/init.lua"
  check "neovim plugins installed (>= 12)" \
    test "$(find "$home/.local/share/nvim/lazy" -mindepth 1 -maxdepth 1 -type d | wc -l)" -ge 12
  check "nvim starts without errors, plugins and parsers load" bash -c "cd $home && runuser -u $U -- /usr/local/bin/nvim --headless \
    +'lua io.stdout:write(\"err=[\" .. vim.v.errmsg .. \"] cmds=\" .. vim.fn.exists(\":NvimTreeToggle\") .. vim.fn.exists(\":Telescope\") .. vim.fn.exists(\":Mason\") .. \" ts=\" .. tostring(vim.treesitter.language.add(\"javascript\") == true) .. \"\\n\")' \
    +qa 2>&1 | tee /tmp/nvimcheck; grep -q 'err=\[\] cmds=222 ts=true' /tmp/nvimcheck"
else
  check "editor is nvim" test "$editor" = /usr/bin/nvim
  check "init.lua installed" cmp /src/files/nvim/init.lua "$home/.config/nvim/init.lua"
  check "neovim plugins installed (>= 14)" \
    test "$(find "$home/.local/share/nvim/lazy" -mindepth 1 -maxdepth 1 -type d | wc -l)" -ge 14
  check "nvim starts without errors and plugins load" bash -c "cd $home && runuser -u $U -- nvim --headless \
    +'lua io.stdout:write(\"err=[\" .. vim.v.errmsg .. \"] cmds=\" .. vim.fn.exists(\":NERDTreeToggle\") .. vim.fn.exists(\":ALEGoToDefinition\") .. \"\\n\")' \
    +qa 2>&1 | tee /tmp/nvimcheck; grep -q 'err=\[\] cmds=22' /tmp/nvimcheck"
fi

section "languages"
check_languages "$MODE"

section "ownership"
check "nothing in $home is owned by root" bash -c "test -z \"\$(find $home ! -user $U -print -quit)\""

# --- result ------------------------------------------------------------------

echo
if [[ $failures -eq 0 ]]; then
  printf '\033[32mall checks passed\033[0m (Debian %s, %s)\n' "${VERSION_ID:-?}" "$MODE"
else
  printf '\033[31m%d check(s) failed\033[0m (Debian %s, %s)\n' "$failures" "${VERSION_ID:-?}" "$MODE"
  echo "--- first run log:"
  cat /tmp/run1.log
  exit 1
fi
