# TODO: review findings

Bugs found in a review of the scripts (2026-12-19). None of them is covered by a
spec yet; fix each test-first (failing spec, fix, `spec/check.sh`).

## Bugs

### 1. Experimental mode leaves `vi`/`vim` on Debian's old Neovim

`configure_neovim_experimental` (`setup.sh`) sets the `editor` alternative to
`/usr/local/bin/nvim` but never touches `vi`/`vim`. Debian's `neovim` package
points them at `/usr/bin/nvim` (0.10). After `setup-vim.sh experimental` from
modern (or re-running `setup.sh … experimental` on a modern machine), `vi`/`vim`
start Neovim 0.10 with the experimental config, which uses `vim.lsp.config` /
`vim.lsp.enable` (`lsp.lua`, needs 0.11+) and nvim-treesitter `main`: startup
errors. `view`, `vimdiff` and `ex` go through the same Neovim.

Fix: as legacy mode does (commit 0e645d5), register `$LOCAL_BIN/nvim` for
`vi`/`vim` and `--set` them. Add an integration check that `vi` runs the upstream
Neovim after a modern → experimental switch.

### 2. `setup-clean-backup.sh` misses backups when `~/.config/nvim` is a symlink

`find "$nvim" -mindepth 1 …` does not follow a symlinked starting point, which is
common with a dotfiles repo (and `setup.sh` writes its backups through it).
Reproduced: `~/.config/nvim -> dots/nvim` holding
`lua/plugins/ale.lua.bak.20261219080730` gives "no backups found".

Fix: `find -H "$nvim" …` (or `"$nvim/"`).

### 3. A BEGIN marker without its END drops the rest of the file

The awk filters in `configure_sshd_block` (`setup.sh`) and `write_nvm_block`
(`setup-nodejs.sh`) skip from BEGIN until END. If the `# END …` line was deleted
by hand, everything after BEGIN is lost: silently for `~/.bashrc`; for
`sshd_config`, `sshd -t` may still pass with most of the config gone (a `.bak` is
kept).

Fix: only strip the block when a matching END exists, otherwise die with a clear
message.

### 4. `setup.sh … modern` after experimental keeps the upstream Neovim

Only `setup-vim.sh` removes the `/usr/local/bin/nvim` link
(`remove_upstream_nvim_link`). Re-running the README one-liner in modern mode
leaves `nvim` on PATH as upstream 0.13 while `editor` is `/usr/bin/nvim` (0.10),
and the headless `Lazy! sync` runs the 0.13 binary. CLAUDE.md says `setup.sh`
"stays as it is", so this may be intended; if so, note it in the README.

### 5. A TPM directory without `.git` aborts the whole setup

`configure_tmux` checks only `~/.tmux/plugins/tpm/.git`. If the directory exists
without it (copied by hand, a leftover partial clone), `git clone` fails
("destination path already exists") and `set -e` stops the run. So does a network
failure, whereas plugin-install failures only warn.

## Minor

- `install_release` replaces a real `/usr/local/bin/nvim` (or `lumen`,
  `tree-sitter`), e.g. from a Neovim `make install`, with `ln -sfn`, without a
  backup or warning.
- If a run installs the sshd drop-in but `systemctl reload-or-restart` fails, the
  next run sees the drop-in unchanged and never reloads. `verify_sshd_password_off`
  still reports "verified", because `sshd -T` reads the files, not the running
  daemon.
- `setup-vim.sh` on a machine without `sudo` (before `setup.sh`) fails with
  `sudo: command not found` instead of a clear message.
- The "found N key(s)" count in `install_authorized_keys` counts every non-blank
  line, comments included.
