# shellcheck shell=bash
# OS detection reads the sandbox's os-release, never the host's (CI runs on Ubuntu).

test_debian_passes_the_os_check_without_warnings() {
  printf 'PRETTY_NAME="Debian GNU/Linux 11 (bullseye)"\nID=debian\nVERSION_ID="11"\n' >"$SANDBOX/etc/os-release"
  check_os
  assert_eq 0 "${#WARNINGS[@]}" "warnings"
}

test_other_distribution_warns_but_continues() {
  printf 'NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\n' >"$SANDBOX/etc/os-release"
  check_os
  [[ "${WARNINGS[*]}" == *"does not look like Debian"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
}

test_missing_os_release_warns() {
  rm -f "$SANDBOX/etc/os-release"
  check_os
  [[ "${WARNINGS[*]}" == *"does not look like Debian"* ]] || fail "expected a warning, got: ${WARNINGS[*]}"
}
