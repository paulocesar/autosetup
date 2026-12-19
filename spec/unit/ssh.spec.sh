# shellcheck shell=bash
# SC2034: variables set here are read by the sourced setup.sh.
# shellcheck disable=SC2034
# SSH: authorized_keys from GitHub, key-only sshd drop-in, old-OpenSSH handling, rollback.

AK() { printf '%s' "$HOME/.ssh/authorized_keys"; }
blob() { cut -d' ' -f2 "$1"; }   # key material of a one-key .pub file

# --- authorized_keys -------------------------------------------------------

test_installs_github_keys_with_safe_permissions() {
  install_authorized_keys >/dev/null
  assert_same_file "$SANDBOX/fixtures/keys" "$(AK)"
  assert_mode "$HOME/.ssh" 700
  assert_mode "$(AK)" 600
}

test_fetches_keys_of_github_user_by_default() {
  GITHUB_USER=someone
  AUTHORIZED_KEYS_URL=""
  install_authorized_keys >/dev/null
  assert_called '^curl .*https://github.com/someone\.keys'
}

test_keys_url_can_be_overridden() {
  AUTHORIZED_KEYS_URL="file://$SANDBOX/test.keys"
  install_authorized_keys >/dev/null
  assert_called "^curl .*file://$SANDBOX/test\.keys"
  assert_not_called 'github\.com'
}

test_keeps_existing_keys_and_drops_duplicates() {
  mkdir -p "$HOME/.ssh"
  {
    echo "ssh-rsa AAAAOTHERKEY other@laptop"
    echo "from=\"10.0.0.1\" ssh-ed25519 $(blob "$SANDBOX/key1.pub") key1-with-options"
  } >"$(AK)"

  install_authorized_keys >/dev/null

  assert_eq 3 "$(wc -l <"$(AK)")" "key count (other + key1 + key2)"
  assert_contains "$(AK)" "AAAAOTHERKEY other@laptop"
  assert_contains "$(AK)" "key1-with-options"
  assert_contains "$(AK)" "$(blob "$SANDBOX/key2.pub")"
}

test_existing_file_without_trailing_newline_is_merged_cleanly() {
  mkdir -p "$HOME/.ssh"
  printf 'ssh-rsa AAAAOTHERKEY other@laptop' >"$(AK)"
  install_authorized_keys >/dev/null
  assert_eq 3 "$(wc -l <"$(AK)")" "key count"
  assert_eq "ssh-rsa AAAAOTHERKEY other@laptop" "$(head -1 "$(AK)")" "first line kept intact"
}

# --- skipping the hardening ------------------------------------------------

assert_hardening_skipped() {
  assert_no_file "$SSHD_DROPIN"
  assert_eq "$ORIGINAL_SSHD_CONFIG" "$(cat "$SSHD_CONFIG")" "sshd_config must be untouched"
  [[ "${WARNINGS[*]}" == *"password login is still enabled"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
  assert_not_called '^systemctl reload'
}

test_download_failure_skips_hardening() {
  ORIGINAL_SSHD_CONFIG="$(cat "$SSHD_CONFIG")"
  export STUB_CURL_FAIL=keys
  configure_ssh >out 2>&1
  assert_hardening_skipped
}

test_file_without_valid_keys_skips_hardening() {
  ORIGINAL_SSHD_CONFIG="$(cat "$SSHD_CONFIG")"
  echo "<html>not a key</html>" >"$SANDBOX/fixtures/keys"
  configure_ssh >out 2>&1
  assert_hardening_skipped
}

test_empty_key_list_skips_hardening() {
  ORIGINAL_SSHD_CONFIG="$(cat "$SSHD_CONFIG")"
  : >"$SANDBOX/fixtures/keys"
  configure_ssh >out 2>&1
  assert_hardening_skipped
}

test_failed_key_download_keeps_existing_authorized_keys() {
  mkdir -p "$HOME/.ssh"
  echo "ssh-rsa AAAAOTHERKEY other@laptop" >"$(AK)"
  export STUB_CURL_FAIL=keys
  configure_ssh >out 2>&1
  assert_eq "ssh-rsa AAAAOTHERKEY other@laptop" "$(cat "$(AK)")"
}

# --- sshd drop-in ----------------------------------------------------------

test_writes_key_only_dropin_and_reloads_sshd() {
  configure_ssh >out 2>&1
  assert_contains "$SSHD_DROPIN" "PubkeyAuthentication yes"
  assert_contains "$SSHD_DROPIN" "PasswordAuthentication no"
  assert_contains "$SSHD_DROPIN" "KbdInteractiveAuthentication no"
  assert_contains "$SSHD_DROPIN" "PermitRootLogin prohibit-password"
  assert_called '^systemctl enable --now ssh$'
  assert_called '^systemctl reload-or-restart ssh$'
  assert_contains out "verified: password login is off"
}

test_keys_are_installed_before_password_login_is_disabled() {
  configure_ssh >/dev/null 2>&1
  local keys_line dropin_line
  keys_line="$(grep -n '^install .*authorized_keys$' "$SANDBOX/calls.log" | cut -d: -f1)"
  dropin_line="$(grep -n '^install .*00-autosetup.conf$' "$SANDBOX/calls.log" | cut -d: -f1)"
  [[ -n $keys_line && -n $dropin_line ]] || fail "expected both installs in the call log"
  [[ $keys_line -lt $dropin_line ]] || fail "authorized_keys was written after the drop-in"
}

test_old_openssh_gets_challenge_response_option() {
  export STUB_SSHD_OLD=1
  configure_ssh >/dev/null 2>&1
  assert_contains "$SSHD_DROPIN" "ChallengeResponseAuthentication no"
  assert_not_contains "$SSHD_DROPIN" "KbdInteractiveAuthentication"
}

test_missing_include_is_added_on_top_with_backup() {
  printf '# Debian 10 style\nPort 22\n' >"$SSHD_CONFIG"
  cp "$SSHD_CONFIG" "$SANDBOX/original"

  configure_ssh >out 2>&1

  assert_eq "Include /etc/ssh/sshd_config.d/*.conf" "$(head -1 "$SSHD_CONFIG")"
  assert_eq "$(cat "$SANDBOX/original")" "$(tail -n +2 "$SSHD_CONFIG")" "rest of sshd_config"
  assert_same_file "$SANDBOX/original" "$SSHD_CONFIG.bak.$TIMESTAMP"
  assert_file "$SSHD_DROPIN"
}

test_existing_include_leaves_sshd_config_alone() {
  cp "$SSHD_CONFIG" "$SANDBOX/original"
  configure_ssh >/dev/null 2>&1
  assert_same_file "$SANDBOX/original" "$SSHD_CONFIG"
  assert_no_file "$SSHD_CONFIG.bak.$TIMESTAMP"
}

test_rejected_config_is_rolled_back() {
  printf 'Port 22\n' >"$SSHD_CONFIG"
  export STUB_SSHD_T_FAIL=1

  if run_step out configure_ssh; then fail "expected configure_ssh to fail"; fi

  assert_contains out "rolled back"
  assert_eq "Port 22" "$(cat "$SSHD_CONFIG")" "sshd_config restored"
  assert_no_file "$SSHD_DROPIN"
  assert_not_called '^systemctl reload'
}

test_rejected_config_restores_previous_dropin() {
  echo "# previous drop-in" >"$SSHD_DROPIN"
  export STUB_SSHD_T_FAIL=1
  if run_step out configure_ssh; then fail "expected configure_ssh to fail"; fi
  assert_eq "# previous drop-in" "$(cat "$SSHD_DROPIN")"
}

test_second_run_changes_nothing() {
  configure_ssh >/dev/null 2>&1
  configure_ssh >out 2>&1
  assert_contains out "unchanged: $SSHD_DROPIN"
  assert_eq 1 "$(grep -c '^systemctl reload' "$SANDBOX/calls.log")" "sshd reloads"
}

test_warns_when_sshd_still_allows_passwords() {
  export STUB_SSHD_PASSWORD=yes
  configure_ssh >out 2>&1
  [[ "${WARNINGS[*]}" == *"still allows password login"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
}

# --- old sshd without Include support (OpenSSH < 8.2, Debian <= 10) ----------

BLOCK_BEGIN="# BEGIN autosetup"
BLOCK_END="# END autosetup"

test_sshd_without_include_gets_a_managed_block_on_top() {
  export STUB_SSHD_NO_INCLUDE=1
  printf 'Port 22\nUsePAM yes\n' >"$SSHD_CONFIG"
  cp "$SSHD_CONFIG" "$SANDBOX/original"

  configure_ssh >out 2>&1 || { cat out; fail "configure_ssh failed"; }

  [[ "$(head -1 "$SSHD_CONFIG")" == "$BLOCK_BEGIN"* ]] || { cat "$SSHD_CONFIG"; fail "block must be first"; }
  assert_contains "$SSHD_CONFIG" "PasswordAuthentication no"
  assert_contains "$SSHD_CONFIG" "PubkeyAuthentication yes"
  assert_contains "$SSHD_CONFIG" "$BLOCK_END"
  assert_eq "$(cat "$SANDBOX/original")" "$(sed "1,/^$BLOCK_END/d" "$SSHD_CONFIG")" "rest of sshd_config"
  assert_not_contains "$SSHD_CONFIG" "Include"
  assert_no_file "$SSHD_DROPIN"
  assert_same_file "$SANDBOX/original" "$SSHD_CONFIG.bak.$TIMESTAMP"
  assert_called '^systemctl reload-or-restart ssh$'
  assert_contains out "verified: password login is off"
}

test_managed_block_second_run_changes_nothing() {
  export STUB_SSHD_NO_INCLUDE=1
  printf 'Port 22\n' >"$SSHD_CONFIG"
  configure_ssh >/dev/null 2>&1
  configure_ssh >out 2>&1
  assert_contains out "unchanged: $SSHD_CONFIG"
  assert_eq 1 "$(grep -c "^$BLOCK_BEGIN" "$SSHD_CONFIG")" "managed blocks"
  assert_eq 1 "$(grep -c '^systemctl reload' "$SANDBOX/calls.log")" "sshd reloads"
}

test_managed_block_is_replaced_not_duplicated() {
  export STUB_SSHD_NO_INCLUDE=1
  printf '%s\nPasswordAuthentication yes\n%s\nPort 22\n' "$BLOCK_BEGIN" "$BLOCK_END" >"$SSHD_CONFIG"
  configure_ssh >/dev/null 2>&1
  assert_eq 1 "$(grep -c "^$BLOCK_BEGIN" "$SSHD_CONFIG")" "managed blocks"
  assert_not_contains "$SSHD_CONFIG" "PasswordAuthentication yes"
  assert_contains "$SSHD_CONFIG" "PasswordAuthentication no"
  assert_contains "$SSHD_CONFIG" "Port 22"
}

test_managed_block_rejected_by_sshd_is_rolled_back() {
  export STUB_SSHD_NO_INCLUDE=1 STUB_SSHD_T_FAIL=1
  printf 'Port 22\n' >"$SSHD_CONFIG"
  if run_step out configure_ssh; then fail "expected configure_ssh to fail"; fi
  assert_contains out "rolled back"
  assert_eq "Port 22" "$(cat "$SSHD_CONFIG")" "sshd_config restored"
  assert_no_file "$SSHD_DROPIN"
  assert_not_called '^systemctl reload'
}
