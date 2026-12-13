#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# shellcheck disable=SC2016  # the stubs' code runs in the stubs, not in this shell
# omarchy-mu-security-tpm: TPM2 unlock is never turned on over several people's key
# slots, and can always be turned off. Omarchy's commands are stubs; $T/active stands
# for its saved state and $T/on-disk for what the disk really has.
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

setup() {
  mkdir -p "$T/stubs"
  export PATH="$T/stubs:$PATH"
  printf '#!/bin/bash\necho "security-tpm $*" >>"$T/calls"\n' >"$T/stubs/omarchy-security-tpm"
  printf '#!/bin/bash\nexec "$@"\n' >"$T/stubs/sudo"
  cat >"$T/stubs/omarchy-luks-tpm2" <<'STUB'
#!/bin/bash
echo "luks-tpm2 $*" >>"$T/calls"
case $1 in
  --active) [[ -f $T/active ]] ;;
  __reconcile)
    [[ ! -f $T/broken ]] || exit 1
    if [[ -f $T/on-disk ]]; then touch "$T/active"; else rm -f "$T/active"; fi ;;
esac
STUB
  printf '#!/bin/bash\necho "helper $*" >>"$T/calls"\n[[ ! -f $T/helper-fails ]]\n' >"$T/stubs/omarchy-mu-user-helper"
  printf '#!/bin/bash\ncat "$T/groups"\n' >"$T/stubs/id"
  printf '#!/bin/bash\ncat "$T/passwd"\n' >"$T/stubs/getent"
  chmod +x "$T/stubs/"*
  echo "wheel owner" >"$T/groups"
  people owner
  : >"$T/calls"
}
people() {
  local uid=1000 name
  echo "root:x:0:0::/root:/bin/bash" >"$T/passwd"
  for name in "$@"; do
    echo "$name:x:$uid:$uid::/home/$name:/bin/bash" >>"$T/passwd"
    uid=$((uid + 1))
  done
}
managed() { mkdir -p "$T/etc/omarchy-multiuser"; }
run() { omarchy-mu-security-tpm "$@" >"$T/out" 2>&1; }
refused() {
  run && fail "went ahead: $(cat "$T/out")"
  assert_not_contains "$T/calls" security-tpm
}

test_one_person_gets_omarchys_as_is() {
  setup
  run || fail "exit $?: $(cat "$T/out")"
  assert_eq "$(cat "$T/calls")" "security-tpm "
}

test_a_second_person_stops_turning_it_on() {
  setup
  people owner ana
  refused
  assert_contains "$T/out" "every password on the system disk"
}

test_accounts_with_their_own_keys_stop_turning_it_on() {
  setup
  managed
  refused
}

test_turning_it_off_stays_available() {
  setup
  managed
  people owner ana
  touch "$T/active" "$T/on-disk"
  run || fail "exit $?: $(cat "$T/out")"
  # The stale records go before the slot comes back.
  assert_eq "$(grep -v luks-tpm2 "$T/calls" | paste -sd,)" "helper forget-stale-slots,security-tpm "
  assert_not_contains "$T/out" "Change Password"
}

test_turning_it_off_says_who_needs_a_new_password() {
  setup
  managed
  people owner ana
  touch "$T/active" "$T/on-disk"
  printf '#!/bin/bash\nrm "$T/active"\n' >"$T/stubs/omarchy-security-tpm"
  run || fail "exit $?: $(cat "$T/out")"
  assert_contains "$T/out" "Change Password"
}

test_records_that_cannot_be_updated_stop_turning_it_off() {
  setup
  managed
  people owner ana
  touch "$T/active" "$T/on-disk" "$T/helper-fails"
  refused
  assert_contains "$T/out" "nothing was changed on the disk"
}

# The state says on but the disk doesn't: Omarchy's command would offer to turn it on.
test_a_stale_state_does_not_open_the_way_to_turning_it_on() {
  setup
  managed
  touch "$T/active"
  refused
}

test_a_disk_that_cannot_be_checked_is_refused() {
  setup
  managed
  touch "$T/active" "$T/on-disk" "$T/broken"
  refused
  assert_contains "$T/out" "nothing was changed"
}

test_only_administrators() {
  setup
  echo "omarchy-users" >"$T/groups"
  refused
  assert_contains "$T/out" "Only an administrator"
}

test_status_is_everyones() {
  setup
  managed
  people owner ana
  echo "omarchy-users" >"$T/groups"
  run status || fail "exit $?: $(cat "$T/out")"
  assert_eq "$(cat "$T/calls")" "security-tpm status"
}

run_tests
