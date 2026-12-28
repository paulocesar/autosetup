# CLAUDE.md

This file gives Claude Code guidance for working in this repository.

## Project goal

`setup.sh` sets up a fresh **Debian** machine (target: Debian 13 "trixie") for
development for a user given on the command line. The repo holds the script and the dotfiles it
installs, so a new machine can be set up from a single clone.

The repo lives at `https://github.com/paulocesar/autosetup`. It is **public**:
the README one-liner clones it anonymously, and anyone can read everything in it
(files, history, commit metadata, CI logs, PRs). The install is the one-line command in
`README.md`. Run as root on a fresh machine, it installs `git`, clones (or pulls) the
repo into `/opt/autosetup`, and runs `/opt/autosetup/setup.sh <user> <github-user>`. Keep that command working: the script must run as root
from any cwd, and running it again over an existing clone must be safe.
`README.md` is user-facing: when steps, packages or variables change, update it in
the same change. Never commit secrets, private keys or
machine-specific data: everything in the repo is world-readable.

## Modes

`setup.sh <user> <github-user> [modern|legacy|experimental]` (`--help` prints usage).
`user` and `github-user` are required: no personal defaults in the script, and a lone
`./setup.sh legacy` must fail rather than configure a user called "legacy". The GitHub
username is validated (it goes into a URL). Mode defaults to `modern`:

- **modern**: Neovim + the Lua config in `files/nvim/`.
- **legacy**: for old servers whose Neovim is too old for the Lua config. Installs
  the `vim` package and `files/vim/vimrc` as `~/.vimrc` with vim-plug
  (`~/.vim/autoload/plug.vim`), runs `vim.basic -E -s +PlugInstall +qall`, and sets
  `update-alternatives --set` for `vim`, `vi` and `editor` to `/usr/bin/vim.basic`
  (Debian's neovim package also provides `vim`/`vi`; installed first, it keeps them,
  so `vim` would start Neovim). Every other step is the same.
  The README has a separate one-liner ending in `setup.sh paulo paulocesar legacy`.
- **experimental**: modern Lua plugins (lualine, nvim-tree, telescope, nvim-surround,
  built-in `gc`, nvim-treesitter `main`, native LSP via nvim-lspconfig + mason, blink.cmp)
  from `files/nvim-experimental/`. Needs Neovim >= 0.12, so instead of the `neovim`
  package `install_release_tools` installs pinned upstream releases of Neovim, the
  tree-sitter CLI and lumen (`install_release`: download to a temp file, check the
  sha256 pinned in `setup.sh` per architecture (x86_64, aarch64; `check_arch` rejects
  others before anything changes), unpack in a staging dir under `$OPT_DIR`, move to
  `$OPT_DIR/<name>-<version>`, link `$LOCAL_BIN/<name>`). Extra packages:
  `build-essential ripgrep fd-find unzip`. Plugins and parsers install headless with
  `$LOCAL_BIN/nvim` (`+Lazy! sync`, then `+TSInstallConfigured`); the editor is
  `update-alternatives --install /usr/bin/editor editor /usr/local/bin/nvim 40` + `--set`.
  To upgrade a release, change its version and both checksums (from the GitHub release
  assets' `digest`). `install_nvim_config` renames `lua/config/*.lua` and
  `lua/plugins/*.lua` files that the current mode doesn't ship to `*.bak.<timestamp>`,
  so switching between modern and experimental never loads the other mode's plugins.
  The README has a separate one-liner ending in `setup.sh paulo paulocesar experimental`.

`files/vim/vimrc` is the original `init.vim`, copied verbatim. A change to editor
behaviour (options, mappings, plugins) must be made in **both** `files/vim/vimrc`
and `files/nvim/`, unless the user says it applies to one mode only.
**Supported languages** (every mode): javascript, typescript, go, lua, html, css,
json, xml, jsx. `in_container.sh` opens a sample file of each and requires the right
filetype with highlighting on (syntax, or treesitter in experimental/Neovim's Lua);
a new language needs a sample there, a parser in experimental's `languages.lua`, and
a syntax plugin in both classic configs if Vim 8.1 (Debian 10) lacks it.
`files/nvim-experimental/` shares `init.lua` and `lua/config/{options,keymaps,commands,colors,lazy}.lua`
with `files/nvim/` byte for byte (a spec checks it): change those in both trees. Its
plugin specs are its own; keep the old mappings working there when changing plugins.

## What `setup.sh` must do

1. **Base packages**:
   `apt install -y sudo git zsh tmux tmuxinator curl ca-certificates openssh-server`
   plus `neovim` (modern), `vim` (legacy) or `build-essential ripgrep fd-find unzip`
   (experimental, whose Neovim comes from upstream)
   (`curl` + `ca-certificates` for the HTTPS downloads, `openssh-server` for SSH).
   `setup.sh` does not touch apt sources: on end-of-life Debian (10, 11) the user must
   point them at `archive.debian.org` first (README explains how).
2. **Passwordless sudo for `<user>`**: write `/etc/sudoers.d/<user>` with
   `<user> ALL=(ALL) NOPASSWD:ALL`, mode `0440`, and check it with
   `visudo -cf` before leaving it in place.
3. **SSH server, key-only login**:
   - Get the public keys from GitHub, `https://github.com/<github-user>.keys`
     (`GITHUB_USER`, from the 2nd argument), with
     `curl -fsSL`, and write them to `~<user>/.ssh/authorized_keys` (dir `0700`,
     file `0600`, owned by `<user>`) **before** turning off password auth.
     No key file is kept in the repo.
   - Safety: download to a temp file first and check it holds at least one valid key
     (non-empty, and `ssh-keygen -l -f` accepts it). If the download fails or holds no
     keys, **abort the SSH hardening** (keep the current `authorized_keys` and leave
     password auth alone) and print a clear error. Merge with any keys already in
     `authorized_keys` and drop duplicates; don't wipe them.
   - Put the hardening in a drop-in, `/etc/ssh/sshd_config.d/00-autosetup.conf`:
     `PasswordAuthentication no`, `KbdInteractiveAuthentication no`,
     `PubkeyAuthentication yes`, `PermitRootLogin prohibit-password`.
   - Old OpenSSH (legacy servers): OpenSSH < 8.7 doesn't know
     `KbdInteractiveAuthentication`, so use `ChallengeResponseAuthentication` when
     `sshd -t -o KbdInteractiveAuthentication=no` fails.
   - sshd_config only supports `Include` from OpenSSH 8.2 (Debian 10 has 7.9).
     `sshd_supports_include` probes it with `sshd -t -f` on a tiny file.
     - Supported: use the drop-in. If the main `sshd_config` lacks
       `Include /etc/ssh/sshd_config.d/*.conf`, add it at the top (with a backup).
     - Not supported: write the settings as a `# BEGIN autosetup` ... `# END autosetup`
       block at the top of `sshd_config` (the first value of an option wins), replacing
       any older block (matched by the `# BEGIN autosetup` prefix), with a backup.
     These are the only edits allowed in the main `sshd_config`.
   - Check with `sshd -t`. On failure, roll back both files and stop. Then
     `systemctl enable --now ssh` and `systemctl reload-or-restart ssh`, then confirm
     `sshd -T` reports `passwordauthentication no` (warn if not).
4. **tmux**: install `files/tmux/.tmux.conf` to `~/.tmux.conf` and clone TPM
   (`https://github.com/tmux-plugins/tpm` → `~/.tmux/plugins/tpm`), which the config needs.
5. **Editor**, by mode. Legacy: Vim; experimental: upstream Neovim (see "Modes"). Modern, **Neovim**: install the Lua config from `files/nvim/` to `~/.config/nvim/`
   (see "Neovim migration" below). Make it the system default editor
   without a prompt: `update-alternatives --set editor /usr/bin/nvim` (the
   non-interactive form of `update-alternatives --config editor`; the Debian
   `neovim` package already registers `/usr/bin/nvim` as an `editor` alternative).
6. **Oh My Zsh**: unattended install as `<user>`
   (`RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended`),
   then `chsh -s "$(command -v zsh)" <user>`.

## Separate scripts

Independent of `setup.sh` (which stays as it is); all run as the normal user.

- **`setup-vim.sh [modern|legacy|experimental]`** (default `modern`): switches the
  editor of the user who runs it. It sources `setup.sh` for the editor steps
  (`editor_packages`, `configure_neovim`, `configure_vim`, `install_release_tools`,
  `configure_neovim_experimental`) and does nothing else (no ssh/sudo/zsh/tmux). Not
  root: `exec sudo -- <script> <args>` (after argument checks); as root, the target
  user is `SUDO_USER` (plain root is refused). Packages: `git curl ca-certificates` +
  `editor_packages`. Switching to modern removes `$LOCAL_BIN/nvim` only if it links
  into `$OPT_DIR/nvim-*`, and moves `~/.local/share/nvim/site/{parser,parser-info,queries}`
  aside (built by older experimental installs, too new for Neovim 0.10). Experimental's
  nvim-treesitter installs into `stdpath("data")/treesitter`, off Neovim 0.10's path.
  **`setup-vim.sh <mode> config`** (mode required) only copies the mode's config files
  (`install_nvim_config` / `install_vim_config`), as the user and without sudo: no apt,
  downloads, plugins, alternatives, link removal or parser moves. It warns when the
  mode's editor (`DEBIAN_NVIM`, `VIM_BASIC`, `$LOCAL_BIN/nvim`) or vim-plug is missing.
- **`setup-nodejs.sh`**: refuses root. Downloads the nvm installer for the pinned
  `NVM_VERSION`, checks `NVM_INSTALL_SHA256`, runs it with `PROFILE=/dev/null` and an
  existing `NVM_DIR=~/.nvm` (skipped when `nvm --version` already is the pinned one),
  then `nvm install --lts` and `nvm alias default 'lts/*'` (nvm runs in a plain
  `bash -c`, since nvm.sh breaks under `set -u`). A `# BEGIN autosetup nvm` ...
  `# END autosetup nvm` block is replaced or appended in `~/.bashrc` (created if
  missing) and `~/.zshrc` (only if it exists: Oh My Zsh would replace a new one).
- **`setup-clean-backup.sh [--dry-run]`**: refuses root. Removes (`rm -rf`, which
  removes a symlink itself, not its target) the `<name>.bak.<YYYYmmddHHMMSS>` backups
  the setup scripts make, only in their places: `~/.tmux.conf.bak.*`, `~/.vimrc.bak.*`,
  `~/.config/nvim/**/*.bak.*` (pruned: a backed-up dir goes whole), and
  `~/.local/share/nvim/site/{parser,parser-info,queries}.bak.*`. Never system backups
  (`sshd_config.bak.*`). When a setup script gains a new kind of backup, add its place
  here and a spec.
- Their functions have their own names (`vim_main`, `vim_parse_args`, `nodejs_main`,
  `clean_main`, ...) because `spec/lib.sh` sources all four scripts into every sandbox. Each runs
  its main only when executed.

## Script conventions

- Bash, `#!/usr/bin/env bash` with `set -euo pipefail`.
- **Runs as root** (`sudo` may not be installed yet on a fresh machine). Steps that
  belong to the user (dotfiles, Oh My Zsh, TPM, nvim plugins) run as `<user>` through
  `runuser -u <user> --` (`as_user`, which runs the command directly when not root), or are `chown`ed afterwards, so nothing in `$HOME` ends up owned by root.
- **Idempotent**: running it twice must be safe. Check before acting (skip a clone if
  the dir exists, skip Oh My Zsh if `~/.oh-my-zsh` exists). Back up an existing
  dotfile that differs (`file.bak.<timestamp>`) before overwriting it.
- One function per step (`install_packages`, `configure_sudo`, `configure_ssh`, …),
  called in order from `main`. Print short progress logs.
- Paths are relative to the script's own location (`SCRIPT_DIR`), never to the cwd.
- User names come only from the arguments (`TARGET_USER`, `GITHUB_USER`, set by
  `parse_args`); no hard-coded `paulo`/`paulocesar` in `setup.sh`.
- Names that end up in file names must be safe for that place, e.g. the sudoers.d
  file replaces `.` with `_` because sudo ignores files with a dot in their name.
- Check with `spec/check.sh` (shellcheck + unit specs).
- Downloads that get installed as files (vim-plug, keys, installers) go to a temp
  file first and are checked before being moved into place, so a cut-off download
  never leaves a broken file behind that later runs treat as installed.
- Never lock out SSH: valid keys from GitHub are in `authorized_keys` and `sshd -t`
  passes before password auth is turned off and sshd restarts.

## Repository layout

```
README.md                    # project description + one-line install command
setup.sh
setup-vim.sh                 # switch editor mode (sources setup.sh for the steps)
setup-nodejs.sh              # nvm + Node.js LTS for the current user
setup-clean-backup.sh        # remove the setup scripts' *.bak.<timestamp> backups in ~
files/
  tmux/.tmux.conf            # copied from /home/paulo/.tmux.conf
  nvim/                      # Lua rewrite of /home/paulo/.config/nvim/init.vim
    init.lua
    lua/config/{options,lazy,keymaps,autocmds,commands,colors}.lua
    lua/plugins/{languages,ale,ui,editing,navigation}.lua
  nvim-experimental/         # experimental mode: shared lua/config/ + modern plugin specs
    lua/plugins/{languages,lsp,completion,ui,editing,navigation}.lua
  vim/vimrc                  # legacy mode: verbatim copy of the original init.vim
spec/
  check.sh                   # gate: shellcheck + unit specs (pre-commit hook, CI)
  run.sh, lib.sh             # unit spec runner (-k filter, -x) + sandbox/stubs/assertions
  unit/*.spec.sh             # unit specs: args, os, packages, sudo, ssh, editors, releases, zsh,
                             #   main (whole runs), setup_vim, setup_nodejs, setup_clean_backup,
                             #   runner, check, hooks
  integration/               # run.sh (host) + in_container.sh (real install + checks),
                             #   scripts_in_container.sh (setup-vim/-nodejs), langs.sh
.githooks/pre-commit         # runs spec/check.sh -x, blocks red commits
.github/workflows/specs.yml  # CI: shellcheck, unit specs, integration matrix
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
  vim-es6, rust.vim, yats.vim (added later, in both configs: TypeScript syntax, which
  Vim < 8.1.1486 on Debian 10 lacks), ALE (eslint fixer, completion off, `<leader>d/r/i` goto,
  `<leader>j/k` error nav), vim-airline + themes (`papercolor`, tabline on),
  tcomment_vim, vim-surround, vim-tmux-navigator (pairs with the tmux `C-h/j/k/l`
  bindings), NERDTree (`<C-t>` toggle, open on a directory argument, quit when it's the
  last window), ctrlp (ignore `node_modules|DS_Store|.git`). Copilot stays disabled.
- Replacing plugins with Lua-native ones (telescope, nvim-tree, LSP instead of ALE,
  lualine) is out of scope for modern mode; that is what experimental mode is for.
- Plugins install on first launch, or headless from `setup.sh`:
  `runuser -u <user> -- nvim --headless "+Lazy! sync" +qa`.

## Test-driven development (required)

Every change, feature or bug fix, is made test-first:

1. **Red**: write or extend a spec in `spec/unit/<area>.spec.sh` that describes the
   new behaviour, run it, and confirm it fails *for the expected reason* (not a typo
   or a missing file). Expect-failure tests (`if run_step ...; then fail`) pass
   trivially while the code is missing; check they are meaningful once it exists.
2. **Green**: make the smallest change to `setup.sh` (or the files) that passes it.
3. **Refactor** with the suite green, then run `spec/check.sh` (shellcheck + all
   unit specs) before reporting done. Never commit on red.

Quick loop while working: `spec/run.sh -k 'regex' [spec files]` runs matching tests
only; `-x` stops at the first failure. Bug reports start with a spec that reproduces
the bug. If behaviour can only be checked end-to-end (real sshd, apt, editors),
extend `spec/integration/in_container.sh` as well; CI runs it.

The pre-commit hook (`.githooks/pre-commit`, enable with
`git config core.hooksPath .githooks`) runs `spec/check.sh -x` and blocks red commits.

## Testing

### Specs must never change the local machine (required)

Running specs must leave the developer's machine exactly as it was. `setup.sh` rewrites
sshd, sudoers, the login shell, dotfiles and editor alternatives, so a leak could lock
someone out or overwrite their own config.

- **Never run `setup.sh` itself on a development machine.** End-to-end runs happen only
  in throwaway containers (`spec/integration/`, CI).
- Unit specs run only as a normal user (`spec/run.sh` refuses root), each in its own
  sandbox with `HOME`, `TMPDIR` and the system paths redirected, and every command that
  changes the system stubbed.
- When `setup.sh` gains a new system path or command, make it a variable or add a stub
  **before** a spec exercises it. Guard stubs (`sudo`, `useradd`, ...) must stay.
- Specs must not depend on the host either: anything `setup.sh` reads from the system
  (`OS_RELEASE`, `SSHD_CONFIG`, ...) comes from the sandbox, so results are the same on
  this Debian machine and on CI's Ubuntu runner.
- Don't install packages or edit `~` or `/etc` to make specs run; unpack tools into a
  temporary directory instead, or ask the developer.
- After adding specs that touch a new area, check that nothing outside the sandbox
  changed (e.g. no new or modified files in `~`).
- Changing local settings outside the specs (e.g. `git config core.hooksPath`) needs
  the developer's OK first.

### Spec suites

- `spec/check.sh`: shellcheck + unit specs, the gate before committing (and in CI).
  Without shellcheck it only warns locally; `SHELLCHECK=/path` picks a binary.
- `spec/run.sh [-k REGEX] [-x] [files]`: **unit specs**, offline, as a normal user (the runner refuses root).
  `spec/lib.sh` gives each `test_*` function its own bash process and sandbox
  (`$SANDBOX`, `HOME`, `TMPDIR`), puts stub commands first on `PATH` (each logs to
  `$SANDBOX/calls.log`), sources `setup.sh` (it only runs `main` when executed), and
  points its path variables (`SSHD_CONFIG`, `SSHD_DROPIN`, `SSHD_PRIVSEP_DIR`,
  `SUDOERS_DIR`, `OS_RELEASE`, `TARGET_HOME`, `OPT_DIR`, `LOCAL_BIN`, `MACHINE_ARCH`, ...)
  into the sandbox (a Debian 13 x86_64 machine). The curl stub serves fake release
  archives whose binaries log as `opt-<name>`, and the pinned checksums are replaced
  with the fixtures' sums. Stub behaviour is set with
  `STUB_*` env vars (see `spec/lib.sh`). Guard stubs (`sudo`, `useradd`, ...) fail any
  test that calls them; the one exception is the setup-vim.sh spec that checks its
  re-run through sudo, which replaces the sudo stub with a recording one. `lib.sh` also
  sources `setup-vim.sh` and `setup-nodejs.sh`; the curl stub serves a fake nvm
  installer whose `nvm` function logs its calls (`STUB_NVM_VERSION`, `STUB_NVM_EXIT`).
- `spec/integration/run.sh`: **integration specs**. `in_container.sh` runs inside
  throwaway `debian:13` (modern and experimental), `debian:11` and `debian:10` (legacy) containers:
  it runs setup.sh twice with `AUTHORIZED_KEYS_URL=file://...` (a generated test key),
  then checks sudo, a real key login over ssh, password login refused, zsh, the editor
  starting cleanly, highlighting for each supported language, ownership, and that the second run changed nothing. Debian 10/11
  containers get `archive.debian.org` apt sources first (end of life). The
  `debian:13 scripts` target runs `scripts_in_container.sh` instead: setup.sh (modern),
  then as the user `setup-vim.sh` experimental → legacy → modern (editor, `nvim` on
  PATH, every language after each switch; a rerun changes nothing), `modern config`
  (restores an edited file without sudo),
  `setup-clean-backup.sh` on the backups those switches left (dry run, clean, rerun,
  nvim still starts) and `setup-nodejs.sh` twice (node in zsh and bash is the current LTS). The language
  check lives in `langs.sh`, shared by both. Needs Docker/Podman (not installed on
  this machine; CI runs it).
- CI: `.github/workflows/specs.yml` runs shellcheck, the unit specs and the
  integration matrix on every push. CI's shellcheck is newer than Debian's (0.11 vs
  0.10) and may report new codes (e.g. SC2329 alongside SC2317): when disabling a
  check on purpose, disable both codes. `gh` is installed and logged in here, so
  `gh run list` / `gh api repos/paulocesar/autosetup/actions/jobs/<id>/logs` read CI.

When changing `setup.sh`:
- add or update specs for the change; new system paths become variables so the
  sandbox can redirect them;
- follow the TDD steps above and finish with `spec/check.sh`;
- a spec is only useful if it fails when the behaviour breaks: when adding one, break
  `setup.sh` in a scratch copy and confirm the spec catches it.
