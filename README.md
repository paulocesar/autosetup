# autosetup

Sets up a fresh **Debian** machine (Debian 13 "trixie") for development in one
command. Clone the repo, run `setup.sh`, and the machine is ready: shell, editor,
terminal multiplexer, SSH access and sudo all set up the way I use them.

## Usage

```sh
setup.sh <user> <github-user> [modern|legacy|experimental]
```

- `user`: the existing local user to set up (sudo, SSH keys, shell, dotfiles)
- `github-user`: the GitHub account whose public SSH keys may log in, taken from
  `https://github.com/<github-user>.keys`
- `modern` (default) installs Neovim with the Lua config; `legacy` installs Vim with the
  vimscript config, for old servers; `experimental` installs the latest Neovim with
  modern Lua plugins (see below)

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

### Experimental mode (modern Neovim plugins)

Experimental mode swaps the classic Vim plugins for Lua-native ones. Debian's Neovim
(0.10) is too old for them, so it installs the **upstream Neovim release** instead of
the `neovim` package. Everything else is the same as modern mode. As root:

```sh
apt update && apt install -y git && (git clone https://github.com/paulocesar/autosetup.git /opt/autosetup || git -C /opt/autosetup pull) && /opt/autosetup/setup.sh paulo paulocesar experimental
```

From a clone: `./setup.sh paulo paulocesar experimental`. It needs an x86_64 or arm64
machine.

- **Upstream binaries**: pinned releases of [Neovim](https://github.com/neovim/neovim),
  the [tree-sitter CLI](https://github.com/tree-sitter/tree-sitter) (builds the syntax
  parsers) and [lumen](https://github.com/jnsahaj/lumen) (git diff viewer and AI
  commit messages). Each download is checked against a sha256 pinned in `setup.sh`,
  unpacked into `/opt/<name>-<version>` and linked from `/usr/local/bin`.
  `/usr/local/bin/nvim` becomes the system `editor`.
- **Extra packages**: `build-essential` (compiles the treesitter parsers), `ripgrep`
  and `fd-find` (fast search for telescope), `unzip` (used by mason).
- **Config**: `files/nvim-experimental/`, installed as `~/.config/nvim/`. Options,
  mappings, commands and colors are the same as modern mode; the plugins change:

| Modern | Experimental |
| --- | --- |
| vim-airline (+ tabline) | [lualine](https://github.com/nvim-lualine/lualine.nvim) with a buffer tabline |
| NERDTree (`<C-t>`) | [nvim-tree](https://github.com/nvim-tree/nvim-tree.lua) (`<C-t>`) |
| ctrlp (`<C-p>`), colorscheme-preview | [telescope](https://github.com/nvim-telescope/telescope.nvim): `<C-p>` files, `<leader>g` grep, `:Telescope colorscheme` |
| vim-surround | [nvim-surround](https://github.com/kylechui/nvim-surround) (same `ys`/`cs`/`ds`, `<leader>'`) |
| tcomment_vim | Neovim's built-in `gc` / `gcc` |
| vim-javascript, vim-es6, vim-jsx, vim-jst, yats.vim, rust.vim | [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter) (`*.ejs` as EJS; `*.html` is plain HTML) |
| ALE (`<leader>d/r/i`, `<leader>j/k`) | built-in LSP + [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) + [mason](https://github.com/mason-org/mason.nvim), same keys; `:LspEslintFixAll` instead of `:ALEFix` |
| (completion off) | [blink.cmp](https://github.com/saghen/blink.cmp) completion |

No language server is installed for you: open `:Mason` and install the ones you use
(e.g. `typescript-language-server`, `eslint-lsp`, `gopls`, `lua-language-server`,
`html-lsp`, `css-lsp`, `json-lsp`, `lemminx`; the npm-based ones need Node.js, gopls
needs Go). Servers for these languages (and `rust-analyzer`) are also used when they
are already on your `PATH`. lumen's AI features need a provider and API
key; see its README.

Switching between modern and experimental is safe: plugin files of the other mode in
`~/.config/nvim/lua/` are renamed to `*.bak.<timestamp>` so lazy.nvim no longer loads
them.

## Separate scripts: editor, Node.js, backups

Three more scripts live next to `setup.sh` (in `/opt/autosetup` after the install).
They are independent of it: run them whenever you like, as many times as you like.
Run them as your **normal user**, not root.

### `setup-vim.sh`: switch the editor

```sh
/opt/autosetup/setup-vim.sh [modern|legacy|experimental]    # default: modern
/opt/autosetup/setup-vim.sh <modern|legacy|experimental> config    # only the config files
```

Sets up the editor of the chosen mode for you (the same steps `setup.sh` runs for
that mode), and nothing else: SSH, sudo, the shell and tmux are left alone. Run it
again with another mode to switch back and forth. It re-runs itself with `sudo` for
the system parts (packages, `/opt`, the `editor` alternative), so it works out of
the box after `setup.sh`, which gives you passwordless sudo.

- It installs only what the mode needs: `git`, `curl`, `ca-certificates`, plus the
  mode's editor packages.
- Going back to `modern` removes the `/usr/local/bin/nvim` link of experimental mode,
  so `nvim` is Debian's Neovim again. The upstream release stays in `/opt` (switching
  back to experimental needs no download), and so do `tree-sitter` and `lumen`.
  Treesitter parsers that older experimental installs built into
  `~/.local/share/nvim/site` are renamed to `*.bak.<timestamp>`, since Debian's Neovim
  would try to load them and they are too new for it.
- With `config` after the mode (e.g. `setup-vim.sh experimental config`) it only copies
  that mode's config files into your home, for when the editor is already installed. It
  installs no packages or plugins, leaves the default editor alone and doesn't use
  `sudo`. Files that differ are backed up to `*.bak.<timestamp>` first. The mode is
  required here, and you get a warning if its editor isn't installed. Neovim installs
  missing plugins when it starts; after a change to the plugin list run `:PlugInstall`
  in legacy Vim, and after a change to the parser list `:TSInstallConfigured` in
  experimental mode.

### `setup-nodejs.sh`: nvm and Node.js LTS

```sh
/opt/autosetup/setup-nodejs.sh
```

Installs [nvm](https://github.com/nvm-sh/nvm) (a pinned release; its installer is
checked against a sha256 in the script) into `~/.nvm`, then the current Node.js LTS
release with `nvm install --lts`, and makes it the default node (`nvm alias default
lts/*`). nvm is loaded from a marked `# BEGIN autosetup nvm` block in `~/.bashrc` and
`~/.zshrc`. Open a new shell afterwards to use `node` and `npm`.

- Run it after `setup.sh`: the Oh My Zsh installer replaces `~/.zshrc`, so without
  one it only sets up bash and asks you to run it again.
- Running it again later installs a newer LTS release if there is one (older ones
  stay; `nvm ls` lists them).
- It needs `curl` (installed by `setup.sh`).

### `setup-clean-backup.sh`: remove old backups

```sh
/opt/autosetup/setup-clean-backup.sh [--dry-run]
```

Before replacing a file or switching editor modes, the setup scripts keep the old
version as `<file>.bak.<timestamp>`, e.g.
`~/.config/nvim/lua/plugins/editing.lua.bak.20261219080730`. This removes those
backups once you no longer need them; `--dry-run` (`-n`) only lists them.

It only looks in the places the setup scripts write backups to, and only removes
names ending in `.bak.` plus a 14-digit timestamp:

- `~/.tmux.conf.bak.*` and `~/.vimrc.bak.*`
- `~/.config/nvim/**/*.bak.*`
- `~/.local/share/nvim/site/{parser,parser-info,queries}.bak.*`

Other `.bak` files are left alone, and so is the system backup
`/etc/ssh/sshd_config.bak.*` (the SSH config before key-only login).

## What it does

| Area | What gets set up |
| --- | --- |
| **Packages** | `sudo`, `git`, `zsh`, `tmux`, `tmuxinator`, `curl`, `ca-certificates`, `openssh-server`, plus `neovim` (`vim` in legacy mode; `build-essential`, `ripgrep`, `fd-find`, `unzip` in experimental mode) |
| **sudo** | `<user>` can run `sudo` without a password (`/etc/sudoers.d/<user>`; a `.` in the name becomes `_`, since sudo skips files with dots) |
| **SSH** | sshd enabled and running, **key-only login**: password login turned off. Authorized keys come from `https://github.com/<github-user>.keys` |
| **zsh** | [Oh My Zsh](https://ohmyz.sh/) installed, zsh set as `<user>`'s login shell |
| **tmux** | `~/.tmux.conf` with vim-style pane navigation, plus [TPM](https://github.com/tmux-plugins/tpm) |
| **Neovim** | Lua config split by area (options, keymaps, autocmds, plugins) using [lazy.nvim](https://github.com/folke/lazy.nvim), and set as the system `editor` with `update-alternatives` |
| **Neovim** (experimental) | Upstream Neovim, tree-sitter CLI and lumen in `/opt`, Lua config with modern plugins (LSP, treesitter, telescope, ...), set as the system `editor` |
| **Vim** (legacy) | `~/.vimrc` with vim-plug and the same plugins and mappings, set as the system `editor` (and as `vim`/`vi`, which Debian's Neovim may otherwise hold) |
| **Languages** (all modes) | Syntax highlighting for JavaScript, TypeScript, Go, Lua, HTML, CSS, JSON, XML and JSX (plus Rust and EJS): built into Vim/Neovim, plus [yats.vim](https://github.com/HerringtonDarkholme/yats.vim) for TypeScript (old Vim has none); treesitter parsers in experimental mode. The integration specs open a file of each in every mode |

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
setup-vim.sh        # switch the editor: modern | legacy | experimental (+ config: files only)
setup-nodejs.sh     # nvm + Node.js LTS for the current user
setup-clean-backup.sh  # remove the *.bak.<timestamp> backups in your home
files/
  tmux/.tmux.conf   # tmux config
  nvim/
    init.lua        # entry point: loads the modules below in order
    lua/config/     # options, lazy (plugin manager), keymaps, autocmds, commands, colors
    lua/plugins/    # plugin specs: languages, ale, ui, editing, navigation
  nvim-experimental/  # experimental mode: same lua/config/, modern plugin specs:
                      #   languages (treesitter), lsp, completion, ui, editing, navigation
  vim/vimrc         # legacy mode: the original vimscript config, installed as ~/.vimrc
spec/               # unit + integration specs, check.sh gate (see Testing)
.githooks/          # pre-commit hook: blocks commits while specs are red
.github/workflows/  # CI: shellcheck, unit specs, Debian 13 (modern, experimental)/11/10 containers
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
spec/integration/run.sh                     # debian:13 modern + experimental, debian:11 + debian:10 legacy,
                                            # debian:13 scripts (setup-vim.sh, setup-clean-backup.sh,
                                            #   setup-nodejs.sh)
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
