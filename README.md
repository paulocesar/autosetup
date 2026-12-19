# autosetup

Sets up a fresh **Debian** machine (Debian 13 "trixie") for development in one
command. Clone the repo, run `setup.sh`, and the machine is ready: shell, editor,
terminal multiplexer, SSH access and sudo all set up the way I use them.

## Usage

```sh
setup.sh <user> <github-user> [modern|legacy]
```

- `user`: the existing local user to set up (sudo, SSH keys, shell, dotfiles)
- `github-user`: the GitHub account whose public SSH keys may log in, taken from
  `https://github.com/<github-user>.keys`
- `modern` (default) installs Neovim with the Lua config; `legacy` installs Vim with the
  vimscript config, for old servers (see below)

`./setup.sh --help` prints this.

## Install

On the new machine, as **root** (log in as root, or run `su -` first). Replace
`paulo paulocesar` with your local user and your GitHub username:

```sh
apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh paulo paulocesar
```

If the machine already has `sudo` set up for your user:

```sh
sudo sh -c 'apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh paulo paulocesar'
```

You can run the command again later to pull the latest version and apply it.
The script only changes what isn't already set up.

### Old servers: legacy mode (Vim)

Some old servers ship a Neovim too old for the Lua config. Legacy mode installs
**Vim** instead, with the original vimscript config (`files/vim/vimrc` and
[vim-plug](https://github.com/junegunn/vim-plug)). Everything else is the same.
As root:

```sh
apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh paulo paulocesar legacy
```

From a clone: `./setup.sh paulo paulocesar legacy`.

> **End-of-life Debian (10 "buster", 11 "bullseye"):** their packages have moved to
> `archive.debian.org`, so `apt` fails with 404 errors until the machine's apt sources
> point there. `setup.sh` doesn't change apt sources; fix them first, e.g. for Debian 11:
>
> ```sh
> printf 'deb http://archive.debian.org/debian bullseye main\ndeb http://archive.debian.org/debian-security bullseye-security main\n' >/etc/apt/sources.list
> echo 'Acquire::Check-Valid-Until "false";' >/etc/apt/apt.conf.d/99archive
> ```

## What it does

| Area | What gets set up |
| --- | --- |
| **Packages** | `sudo`, `git`, `zsh`, `tmux`, `tmuxinator`, `curl`, `ca-certificates`, `openssh-server`, plus `neovim` (or `vim` in legacy mode) |
| **sudo** | `<user>` can run `sudo` without a password (`/etc/sudoers.d/<user>`; a `.` in the name becomes `_`, since sudo skips files with dots) |
| **SSH** | sshd enabled and running, **key-only login**: password login turned off. Authorized keys come from `https://github.com/<github-user>.keys` |
| **zsh** | [Oh My Zsh](https://ohmyz.sh/) installed, zsh set as `<user>`'s login shell |
| **tmux** | `~/.tmux.conf` with vim-style pane navigation, plus [TPM](https://github.com/tmux-plugins/tpm) |
| **Neovim** | Lua config split by area (options, keymaps, autocmds, plugins) using [lazy.nvim](https://github.com/folke/lazy.nvim), and set as the system `editor` with `update-alternatives` |
| **Vim** (legacy) | `~/.vimrc` with vim-plug and the same plugins and mappings, set as the system `editor` |

### Safe to re-run

- **Runs more than once safely:** steps that are already done are skipped, and existing
  dotfiles that differ are backed up as `<file>.bak.<timestamp>` before they're replaced.
- **No SSH lockout:** password login is only turned off after valid public keys
  have been downloaded from GitHub and `sshd -t` checks the config. If the key
  download fails, the SSH step is skipped and password login stays on.
- **Old OpenSSH:** sshd before OpenSSH 8.2 (Debian 10 and older) can't read
  `sshd_config.d/`, so the settings go in a marked `# BEGIN autosetup` block at the top
  of `sshd_config` instead (with a backup). On newer sshd, a missing
  `Include /etc/ssh/sshd_config.d/*.conf` line is added. OpenSSH older than 8.7 gets
  `ChallengeResponseAuthentication` instead of `KbdInteractiveAuthentication`. After
  the reload, `sshd -T` confirms password login is really off.

## Repository layout

```
setup.sh            # the installer
files/
  tmux/.tmux.conf   # tmux config
  nvim/
    init.lua        # entry point: loads the modules below in order
    lua/config/     # options, lazy (plugin manager), keymaps, autocmds, commands, colors
    lua/plugins/    # plugin specs: languages, ale, ui, editing, navigation
  vim/vimrc         # legacy mode: the original vimscript config, installed as ~/.vimrc
spec/               # unit + integration specs, check.sh gate (see Testing)
.githooks/          # pre-commit hook: blocks commits while specs are red
.github/workflows/  # CI: shellcheck, unit specs, Debian 13/11/10 containers
```

## Customizing

The user and GitHub account are arguments (see Usage). For tests,
`AUTHORIZED_KEYS_URL` can point the key download somewhere else, e.g.
`AUTHORIZED_KEYS_URL=file:///root/test.pub`.

## Testing

`setup.sh` changes sshd and sudoers, so **never test it by running it on your own
machine**. The specs in `spec/` test it without touching the machine they run on.

**Unit specs**: fast, offline, no root (they refuse to run as root):

```sh
spec/check.sh                        # shellcheck + all unit specs (run before committing)
spec/run.sh                          # all unit specs
spec/run.sh spec/unit/ssh.spec.sh    # one file
spec/run.sh -k 'rollback|include'    # only tests whose name matches
spec/run.sh -x                       # stop at the first failure
```

Each test sources `setup.sh` into a throwaway sandbox directory. Every command that
would change the system (`apt-get`, `systemctl`, `sshd`, `runuser`, `chsh`,
`update-alternatives`, `curl`, `git`, ...) is replaced by a stub that records the call,
and `HOME` and the `/etc` paths point into the sandbox. They need `bash`, `ssh-keygen`
and `visudo` (from the `sudo` package).

**Integration specs**: real end-to-end runs in throwaway Debian containers: install
twice, then a real SSH login with a key, password login refused, sudo, editor startup:

```sh
spec/integration/run.sh                     # debian:13 modern, debian:11 + debian:10 legacy
spec/integration/run.sh debian:11 legacy    # one target
```

They need Docker or Podman (`CONTAINER_ENGINE=podman` to choose) and network access.
Both suites run on every push in GitHub Actions (`.github/workflows/specs.yml`).

### Contributing: test-first

Changes are made test-driven: write a failing spec, make it pass, refactor, and
commit only when `spec/check.sh` is green. Turn on the pre-commit hook, which blocks
commits while lint or specs fail:

```sh
git config core.hooksPath .githooks
```
