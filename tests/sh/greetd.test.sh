#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# The login screen under greetd (Omarchy after 4.6): the configuration
# omarchy-mu-login-select writes at every greetd start, apart from the automatic
# login (slots.test.sh), and omarchy-mu-login-last, which notes who logged in.
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
# shellcheck source=user-stubs.sh
source "$(dirname "$0")/user-stubs.sh"

setup() {
  user_stubs
  printf 'root:x:0:0::/root:/bin/bash\nowner:x:1000:1000:Owner:/home/owner:/bin/bash\nbob:x:1001:1001:Bob:/home/bob:/bin/bash\ngreeter:x:964:964::/var/lib/greeter:/usr/bin/nologin\n' >"$T/etc/passwd"
  printf 'wheel:x:998:owner\nomarchy-users:x:950:bob\n' >"$T/etc/group"
  mkdir -p "$T/etc/pam.d" "$T/var/lib/omarchy-multiuser"
  # An unencrypted disk: login-select never logs anyone in by itself.
  export OMU_SYSTEM_DRIVE=
}

conf() { echo "$T/run/omarchy-multiuser/greetd.toml"; }
clear_greetd() { omarchy-mu-login-select --greetd --clear || fail "clear: exit $?"; }
last() { echo "$1" >"$T/var/lib/omarchy-multiuser/last-user"; }

test_the_console_settings_are_omarchys() {
  setup
  clear_greetd
  assert_contains "$(conf)" "[terminal]"
  assert_contains "$(conf)" "vt = 1"
  assert_contains "$(conf)" "text_mode = false"
  assert_contains "$(conf)" 'user = "greeter"'
}

test_the_login_screen_names_who_logged_in_last() {
  setup
  last bob
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter bob"'
}

test_a_last_user_who_cant_log_in_here_is_not_named() {
  setup
  local who
  for who in greeter root nobody-here '../bob' 'bob"; rm -rf /'; do
    last "$who"
    clear_greetd
    assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter"'
  done
  rm -f "$T/var/lib/omarchy-multiuser/last-user"
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter"'
}

test_the_pam_service_is_ours_only_with_omarchys_beside_it() {
  setup
  clear_greetd
  assert_not_contains "$(conf)" "[general]"
  : >"$T/etc/pam.d/omarchy-mu-login"
  clear_greetd
  assert_not_contains "$(conf)" "[general]"
  : >"$T/etc/pam.d/omarchy-login"
  clear_greetd
  assert_contains "$(conf)" 'service = "omarchy-mu-login"'
  rm "$T/etc/pam.d/omarchy-mu-login"
  clear_greetd
  assert_contains "$(conf)" 'service = "omarchy-login"'
}

test_omarchys_own_users_keep_omarchys_configuration() {
  setup
  for cmd in omarchy-user-helper omarchy-login-select; do
    printf '#!/bin/sh\n' >"$T/usr/bin/$cmd" 2>/dev/null || { mkdir -p "$T/usr/bin"; printf '#!/bin/sh\n' >"$T/usr/bin/$cmd"; }
    chmod +x "$T/usr/bin/$cmd"
  done
  mkdir -p "$T/etc/greetd"
  printf '[default_session]\ncommand = "omarchys"\n' >"$T/etc/greetd/config.toml"
  clear_greetd
  assert_eq "$(cat "$(conf)")" "$(cat "$T/etc/greetd/config.toml")"
  omarchy-mu-login-select --greetd || fail "select"
  assert_eq "$(cat "$(conf)")" "$(cat "$T/etc/greetd/config.toml")"
}

# --- omarchy-mu-login-last ---------------------------------------------------------

login_last() { PAM_TYPE=${2:-open_session} PAM_USER=$1 omarchy-mu-login-last; }

test_a_login_is_noted() {
  setup
  login_last bob || fail "exit $?"
  assert_eq "$(cat "$T/var/lib/omarchy-multiuser/last-user")" bob
  assert_eq "$(stat -c %a "$T/var/lib/omarchy-multiuser/last-user")" 644
  login_last owner
  assert_eq "$(cat "$T/var/lib/omarchy-multiuser/last-user")" owner
}

test_only_opening_a_session_of_someone_who_logs_in_here_counts() {
  setup
  last owner
  login_last bob close_session || fail "failed a PAM step"
  login_last bob auth || fail "failed a PAM step"
  for who in greeter root nobody-here '../bob' ''; do
    login_last "$who" || fail "failed a login of [$who]"
  done
  assert_eq "$(cat "$T/var/lib/omarchy-multiuser/last-user")" owner
}

test_nothing_stops_a_login() {
  setup
  rm -rf "$T/var/lib/omarchy-multiuser"
  : >"$T/var/lib/omarchy-multiuser"
  login_last bob || fail "a login failed on an unwritable state directory"
}

run_tests
