# shellcheck shell=bash
# SC2034: variables set here are read by the sourced setup.sh.
# shellcheck disable=SC2034
# Experimental mode: pinned upstream releases (Neovim, tree-sitter CLI, lumen),
# installed into $OPT_DIR/<name>-<version> and linked from $LOCAL_BIN.

assert_linked() { # name target
  [[ -L "$LOCAL_BIN/$1" ]] || fail "expected a symlink $LOCAL_BIN/$1"
  assert_eq "$2" "$(readlink "$LOCAL_BIN/$1")" "$1 link"
  [[ -x "$2" ]] || fail "expected $2 to be executable"
}

test_release_tools_installs_pinned_neovim_tree_sitter_and_lumen() {
  install_release_tools >/dev/null
  assert_linked nvim "$OPT_DIR/nvim-$NVIM_VERSION/bin/nvim"
  assert_linked tree-sitter "$OPT_DIR/tree-sitter-$TREE_SITTER_VERSION/tree-sitter"
  assert_linked lumen "$OPT_DIR/lumen-$LUMEN_VERSION/lumen"
  assert_called "^curl .*https://github.com/neovim/neovim/releases/download/$NVIM_VERSION/nvim-linux-x86_64\.tar\.gz"
  assert_called "^curl .*https://github.com/tree-sitter/tree-sitter/releases/download/$TREE_SITTER_VERSION/tree-sitter-linux-x64\.gz"
  assert_called "^curl .*https://github.com/jnsahaj/lumen/releases/download/$LUMEN_VERSION/lumen-x86_64-unknown-linux-gnu\.tar\.gz"
}

test_release_tools_pin_real_checksums_in_the_script() {
  # the sandbox replaces the checksums; the script itself must pin real sha256 values
  local line n=0
  while IFS= read -r line; do
    [[ $line =~ \]=([0-9a-f]{64})$ ]] || fail "not a sha256 pin: $line"
    n=$((n + 1))
  done < <(grep -E '^\s+\[(x86_64|aarch64)\]=' "$REPO_DIR/setup.sh")
  assert_eq 6 "$n" "pinned checksums (3 tools x 2 architectures)"
}

test_release_tools_on_arm64_use_the_arm64_assets() {
  MACHINE_ARCH=aarch64
  install_release_tools >/dev/null
  assert_called '^curl .*/nvim-linux-arm64\.tar\.gz'
  assert_called '^curl .*/tree-sitter-linux-arm64\.gz'
  assert_called '^curl .*/lumen-aarch64-unknown-linux-gnu\.tar\.gz'
}

test_unsupported_architecture_fails_early() {
  MACHINE_ARCH=armv7l
  if run_step out check_arch; then fail "expected armv7l to be rejected"; fi
  assert_contains out "unsupported architecture: armv7l"
}

test_supported_architectures_pass_the_check() {
  local a
  for a in x86_64 aarch64; do
    MACHINE_ARCH=$a
    run_step out check_arch || { cat out; fail "expected $a to be accepted"; }
  done
}

test_release_with_a_wrong_checksum_is_rejected_and_not_installed() {
  NVIM_SHA256["x86_64"]=0000000000000000000000000000000000000000000000000000000000000000
  if run_step out install_release_tools; then fail "expected a checksum mismatch to fail"; fi
  assert_contains out "checksum mismatch"
  assert_no_file "$OPT_DIR/nvim-$NVIM_VERSION"
  assert_no_file "$LOCAL_BIN/nvim"
  [[ -z "$(find "$OPT_DIR" -mindepth 1 -maxdepth 1 -name '.nvim*' 2>/dev/null)" ]] ||
    fail "a staging directory was left behind in $OPT_DIR"
}

test_cut_off_release_download_leaves_nothing_behind() {
  export STUB_CURL_FAIL=nvim STUB_CURL_PARTIAL=1
  if run_step out install_release_tools; then fail "expected a failed download to fail"; fi
  assert_contains out "could not download nvim"
  assert_no_file "$OPT_DIR/nvim-$NVIM_VERSION"
  assert_no_file "$LOCAL_BIN/nvim"
}

test_release_tools_second_run_skips_downloads() {
  install_release_tools >/dev/null
  install_release_tools >out
  assert_contains out "nvim $NVIM_VERSION already installed"
  assert_contains out "lumen $LUMEN_VERSION already installed"
  assert_not_contains out "installed:"
  assert_not_contains out "linked:"
  assert_eq 3 "$(grep -c '^curl ' "$SANDBOX/calls.log")" "downloads"
}

test_release_tools_repoint_a_link_to_another_version() {
  mkdir -p "$LOCAL_BIN"
  ln -s /usr/bin/false "$LOCAL_BIN/nvim"
  install_release_tools >out
  assert_linked nvim "$OPT_DIR/nvim-$NVIM_VERSION/bin/nvim"
  assert_contains out "linked: $LOCAL_BIN/nvim"
}

test_release_tools_replace_a_half_installed_version() {
  # e.g. a directory left by an interrupted older run, without the binary
  mkdir -p "$OPT_DIR/nvim-$NVIM_VERSION/share"
  install_release_tools >/dev/null
  assert_linked nvim "$OPT_DIR/nvim-$NVIM_VERSION/bin/nvim"
}
