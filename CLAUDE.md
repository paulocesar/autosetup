# CLAUDE.md

This file gives Claude Code guidance for working in this repository.

## Project goal

`setup.sh` sets up a fresh **Debian** machine (target: Debian 13 "trixie") for
development for the user `paulo`. The repo holds the script and the dotfiles it
installs, so a new machine can be set up from a single clone.

The repo will be **public** at `https://github.com/paulocesar/autosetup`. The
install is the one-line command in `README.md`. Run as root on a fresh machine, it
installs `git`, clones (or pulls) the repo into `/opt/autosetup`, and runs
`/opt/autosetup/setup.sh`. Keep that command working: the script must run as root
from any cwd, and running it again over an existing clone must be safe.
`README.md` is user-facing: when steps, packages or variables change, update it in
the same change. Never commit secrets, private keys or
machine-specific data: everything in the repo is world-readable.

## What `setup.sh` must do

1. **Base packages**:
   `apt install -y sudo git zsh neovim tmux tmuxinator curl ca-certificates openssh-server`
   (`curl` + `ca-certificates` for the HTTPS downloads, `openssh-server` for SSH.)
2. **Passwordless sudo for `paulo`**: write `/etc/sudoers.d/paulo` with
   `paulo ALL=(ALL) NOPASSWD:ALL`, mode `0440`, and check it with
   `visudo -cf` before leaving it in place.
3. **SSH server, key-only login**:
   - Get the public keys from GitHub, `https://github.com/paulocesar.keys`
     (keep the GitHub user in a variable, `GITHUB_USER=paulocesar`), with
     `curl -fsSL`, and write them to `/home/paulo/.ssh/authorized_keys` (dir `0700`,
     file `0600`, owned by `paulo`) **before** turning off password auth.
     No key file is kept in the repo.
   - Safety: download to a temp file first and check it holds at least one valid key
     (non-empty, and `ssh-keygen -l -f` accepts it). If the download fails or holds no
     keys, **abort the SSH hardening** (keep the current `authorized_keys` and leave
     password auth alone) and print a clear error. Merge with any keys already in
     `authorized_keys` and drop duplicates; don't wipe them.
   - Put the hardening in a drop-in, `/etc/ssh/sshd_config.d/00-autosetup.conf`;
     don't edit the main `sshd_config`:
     `PasswordAuthentication no`, `KbdInteractiveAuthentication no`,
     `PubkeyAuthentication yes`, `PermitRootLogin prohibit-password`.
   - Check with `sshd -t`, then `systemctl enable --now ssh` and `systemctl restart ssh`.
4. **tmux**: install `files/tmux/.tmux.conf` to `~/.tmux.conf` and clone TPM
   (`https://github.com/tmux-plugins/tpm` → `~/.tmux/plugins/tpm`), which the config needs.
5. **Neovim**: install the Lua config from `files/nvim/` to `~/.config/nvim/`
   (see "Neovim migration" below). Make it the system default editor
   without a prompt: `update-alternatives --set editor /usr/bin/nvim` (the
   non-interactive form of `update-alternatives --config editor`; the Debian
   `neovim` package already registers `/usr/bin/nvim` as an `editor` alternative).
6. **Oh My Zsh**: unattended install as `paulo`
   (`RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended`),
   then `chsh -s "$(command -v zsh)" paulo`.

## Script conventions

- Bash, `#!/usr/bin/env bash` with `set -euo pipefail`.
- **Runs as root** (`sudo` may not be installed yet on a fresh machine). Steps that
  belong to the user (dotfiles, Oh My Zsh, TPM, nvim plugins) run as `paulo` through
  `runuser -u paulo --`, or are `chown`ed afterwards, so nothing in `$HOME` ends up owned by root.
- **Idempotent**: running it twice must be safe. Check before acting (skip a clone if
  the dir exists, skip Oh My Zsh if `~/.oh-my-zsh` exists). Back up an existing
  dotfile that differs (`file.bak.<timestamp>`) before overwriting it.
- One function per step (`install_packages`, `configure_sudo`, `configure_ssh`, …),
  called in order from `main`. Print short progress logs.
- Paths are relative to the script's own location (`SCRIPT_DIR`), never to the cwd.
- Keep the user name in one variable (`TARGET_USER=paulo`) at the top of the script.
- Check with `shellcheck setup.sh` and `bash -n setup.sh`.
- Never lock out SSH: valid keys from GitHub are in `authorized_keys` and `sshd -t`
  passes before password auth is turned off and sshd restarts.

## Repository layout

```
README.md                    # project description + one-line install command
setup.sh
files/
  tmux/.tmux.conf            # copied from /home/paulo/.tmux.conf
  nvim/                      # Lua rewrite of /home/paulo/.config/nvim/init.vim
    init.lua
    lua/config/{options,lazy,keymaps,autocmds,commands,colors}.lua
    lua/plugins/{languages,ale,ui,editing,navigation}.lua
```

The source files on this machine are the reference. When they change, copy them
into `files/` again; don't edit them in place from this repo.

## Neovim migration (vimscript → Lua)

The source is `/home/paulo/.config/nvim/init.vim` (vim-plug based). Rewrite it as
Lua split by context; don't use `vim.cmd` wrappers around the old file. Keep
behaviour the same unless asked otherwise.

- **Plugin manager**: replace vim-plug with `lazy.nvim` (bootstrapped from
  `lua/config/lazy.lua`); one spec file per plugin or group under `lua/plugins/`.
- **`config/options.lua`**: leader `<space>`, 2-space indent with `expandtab`,
  `smartindent`, `scrolloff=10`, `number`, `ruler`, `incsearch`/`hlsearch`,
  `ignorecase`+`smartcase`, `splitbelow`/`splitright`, `undofile`, swap/undo/backup
  dirs `~/.tmp//,/tmp//`, `colorcolumn=81`, `laststatus=2`, `autoread`.
- **`config/keymaps.lua`**: `<count><leader>b` buffer jump, `<leader>l`/`<leader>h`
  next/prev buffer, `<leader>q` close buffer and keep the window, `<leader>s` syntax resync,
  `<leader><space>` nohlsearch, `<leader>'` surround `'`→`"`.
- **`config/autocmds.lua`**: strip trailing whitespace on save, `*.html` → `jst`
  syntax, xml `equalprg=xmllint`.
- **`config/colors.lua`**: `notermguicolors`, `default` colorscheme, the custom
  `ColorColumn`/`Search`/`Visual`/`Pmenu`/`PmenuSel` highlights.
- **Commands**: `Gp` / `Gpi` grep commands with the `gp`/`gpi` abbreviations
  (`autocmds.lua` or a small `commands.lua`).
- Plugins that have `keys` in their lazy.nvim spec must also set `lazy = false`
  (ALE, surround, NERDTree); otherwise lazy.nvim only loads them on first key press.
- ALE fixers: the old `b:ale_fixers = ['eslint']` only applied to the first buffer;
  it is now `g:ale_fixers` for the javascript/typescript(+react) filetypes.
- **Plugins carried over**: colorscheme-preview, vim-jsx, vim-jst, vim-javascript,
  vim-es6, rust.vim, ALE (eslint fixer, completion off, `<leader>d/r/i` goto,
  `<leader>j/k` error nav), vim-airline + themes (`papercolor`, tabline on),
  tcomment_vim, vim-surround, vim-tmux-navigator (pairs with the tmux `C-h/j/k/l`
  bindings), NERDTree (`<C-t>` toggle, open on a directory argument, quit when it's the
  last window), ctrlp (ignore `node_modules|DS_Store|.git`). Copilot stays disabled.
- Replacing plugins with Lua-native ones (telescope, nvim-tree, LSP instead of ALE,
  lualine) is out of scope unless the user asks.
- Plugins install on first launch, or headless from `setup.sh`:
  `runuser -u paulo -- nvim --headless "+Lazy! sync" +qa`.

## Testing

`setup.sh` only runs `main` when executed, so tests can `source` it and call single
steps with `runuser`/`install`/`chsh` replaced by shell functions, against a sandbox
`TARGET_HOME`. Full runs: test on a throwaway Debian 13 VM or container, never on this machine directly, because the
script changes sshd and sudoers. Check: `ssh` with the key works, password login is
refused, `sudo -n true` works as `paulo`, `nvim` starts with no errors, and running
`setup.sh` a second time changes nothing.
