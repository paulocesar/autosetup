# shellcheck shell=bash
# SC2034: variables set here are read by the sourced setup.sh.
# shellcheck disable=SC2034
# Package installation per mode.

BASE_PACKAGES=(sudo git zsh tmux tmuxinator curl ca-certificates openssh-server)

assert_base_packages() {
  local p
  for p in "${BASE_PACKAGES[@]}"; do
    assert_called "^apt-get install .* $p( |$)"
  done
}

test_runs_apt_update_before_install() {
  install_packages >/dev/null
  assert_eq "apt-get update -q" "$(sed -n 1p "$SANDBOX/calls.log")" "first apt call"
  assert_called '^apt-get install -y -q '
}

test_modern_installs_neovim_and_base_packages() {
  MODE=modern
  install_packages >/dev/null
  assert_base_packages
  assert_called '^apt-get install .* neovim( |$)'
  assert_not_called '^apt-get install .* vim( |$)'
}

test_legacy_installs_vim_instead_of_neovim() {
  MODE=legacy
  install_packages >/dev/null
  assert_base_packages
  assert_called '^apt-get install .* vim( |$)'
  assert_not_called 'neovim'
}

test_experimental_installs_build_tools_but_no_debian_editor() {
  # Neovim comes from the upstream release instead (Debian's is too old)
  MODE=experimental
  install_packages >/dev/null
  assert_base_packages
  local p
  for p in build-essential ripgrep fd-find unzip; do
    assert_called "^apt-get install .* $p( |$)"
  done
  assert_not_called 'neovim'
  assert_not_called '^apt-get install .* vim( |$)'
}

test_apt_runs_non_interactively() {
  install_packages >/dev/null
  assert_eq noninteractive "$DEBIAN_FRONTEND"
}
