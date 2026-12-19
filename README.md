# autosetup

Sets up a fresh **Debian** machine (Debian 13 "trixie") for development in one
command. Clone the repo, run `setup.sh`, and the machine is ready: shell, editor,
terminal multiplexer, SSH access and sudo all set up the way I use them.

## Install

On the new machine, as **root** (log in as root, or run `su -` first):

```sh
apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh
```

If the machine already has `sudo` set up for your user:

```sh
sudo sh -c 'apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh'
```

You can run the command again later to pull the latest version and apply it.
The script only changes what isn't already set up.

### Old servers: legacy mode (Vim)

Some old servers ship a Neovim too old for the Lua config. Legacy mode installs
**Vim** instead, with the original vimscript config (`files/vim/vimrc` and
[vim-plug](https://github.com/junegunn/vim-plug)). Everything else is the same.
As root:

```sh
apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh legacy
```

From a clone: `./setup.sh legacy`. `./setup.sh --help` lists the modes.

## What it does

| Area | What gets set up |
| --- | --- |
| **Packages** | `sudo`, `git`, `zsh`, `tmux`, `tmuxinator`, `curl`, `ca-certificates`, `openssh-server`, plus `neovim` (or `vim` in legacy mode) |
| **sudo** | User `paulo` can run `sudo` without a password (`/etc/sudoers.d/paulo`) |
| **SSH** | sshd enabled and running, **key-only login**: password login turned off. Authorized keys come from [github.com/paulocesar.keys](https://github.com/paulocesar.keys) |
| **zsh** | [Oh My Zsh](https://ohmyz.sh/) installed, zsh set as `paulo`'s login shell |
| **tmux** | `~/.tmux.conf` with vim-style pane navigation, plus [TPM](https://github.com/tmux-plugins/tpm) |
| **Neovim** | Lua config split by area (options, keymaps, autocmds, plugins) using [lazy.nvim](https://github.com/folke/lazy.nvim), and set as the system `editor` with `update-alternatives` |
| **Vim** (legacy) | `~/.vimrc` with vim-plug and the same plugins and mappings, set as the system `editor` |

### Safe to re-run

- **Runs more than once safely:** steps that are already done are skipped, and existing
  dotfiles that differ are backed up as `<file>.bak.<timestamp>` before they're replaced.
- **No SSH lockout:** password login is only turned off after valid public keys
  have been downloaded from GitHub and `sshd -t` checks the config. If the key
  download fails, the SSH step is skipped and password login stays on.
- **Old OpenSSH:** if `sshd_config` has no `Include /etc/ssh/sshd_config.d/*.conf`
  line (Debian 10 and older), it is added at the top, with a backup. OpenSSH
  older than 8.7 gets `ChallengeResponseAuthentication` instead of
  `KbdInteractiveAuthentication`. After the reload, `sshd -T` confirms password
  login is really off.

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
```

## Customizing

The user names are variables at the top of `setup.sh`:

- `TARGET_USER`: the local user to set up (default `paulo`)
- `GITHUB_USER`: the GitHub account whose public keys may log in over SSH (default `paulocesar`)

Both can also be set in the environment, e.g. `TARGET_USER=alice GITHUB_USER=alice ./setup.sh`.

## Testing

`setup.sh` changes sshd and sudoers, so try changes in a throwaway Debian 13 VM or
container first, not on a machine you depend on.
