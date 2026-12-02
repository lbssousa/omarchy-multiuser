#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# shellcheck disable=SC2016  # the stubs' code runs in the stubs, not in this shell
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

test_the_greeter_can_pass_through_to_its_overrides() {
  setup
  local dir=$T/etc/omarchy-multiuser
  mkdir -m 700 "$dir"
  clear_greetd
  assert_eq "$(stat -c %a "$dir")" 711
  # One already open to listing stays so.
  chmod 755 "$dir"
  clear_greetd
  assert_eq "$(stat -c %a "$dir")" 755
  # SDDM's greeter reads nothing there.
  chmod 700 "$dir"
  omarchy-mu-login-select --clear || fail "sddm clear: exit $?"
  assert_eq "$(stat -c %a "$dir")" 700
}

test_the_login_screen_names_who_logged_in_last() {
  setup
  last bob
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter bob"'
}

test_after_sddm_the_login_screen_names_sddms_last_user() {
  setup
  mkdir -p "$T/var/lib/sddm"
  printf '[Last]\n# The last user\nUser = bob\nSession=/usr/share/wayland-sessions/hyprland.desktop\n\n[Other]\nUser=owner\n' >"$T/var/lib/sddm/state.conf"
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter bob"'
  # Once someone logs in through greetd, that is who it names.
  last owner
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter owner"'
  # SDDM naming someone who can't log in here names nobody.
  rm "$T/var/lib/omarchy-multiuser/last-user"
  printf '[Last]\nUser=greeter\n' >"$T/var/lib/sddm/state.conf"
  clear_greetd
  assert_contains "$(conf)" 'command = "/usr/share/omarchy-multiuser/greeter/greeter"'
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
  mkdir -p "$T/usr/bin"
  for cmd in omarchy-user-helper omarchy-login-select; do
    printf '#!/bin/sh\n' >"$T/usr/bin/$cmd"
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

# --- Switch user's login screen: --greetd-switch and omarchy-mu-greetd-return -------

# logind as a stub: $T/sessions lists, show-seat says $ACTIVE_SESSION, and
# activate is noted; chvt too. The kernel shows $T/active-vt.
switch_stubs() {
  cat >"$T/stubs/loginctl" <<'STUB'
#!/bin/bash
case $1 in
  list-sessions) cat "$T/sessions" 2>/dev/null || echo '[]' ;;
  show-seat) echo "${ACTIVE_SESSION:-}" ;;
  *) echo "loginctl $*" >>"$T/calls"; exit "${ACTIVATE_STATUS:-0}" ;;
esac
STUB
  printf '#!/bin/bash\necho "chvt $*" >>"$T/calls"\n' >"$T/stubs/chvt"
  chmod +x "$T/stubs/loginctl" "$T/stubs/chvt"
  export OMU_ACTIVE_VT=$T/active-vt OMU_RETURN_SETTLE=0
}
switch_conf() { echo "$T/run/omarchy-multiuser/greetd-tty$1.toml"; }
return_file() { echo "$T/run/omarchy-multiuser/switch-tty$1.return"; }

test_switch_users_login_screen_gets_a_console_of_its_own() {
  setup
  switch_stubs
  : >"$T/etc/pam.d/omarchy-login"; : >"$T/etc/pam.d/omarchy-mu-login"
  last bob
  ACTIVE_SESSION=4 omarchy-mu-login-select --greetd-switch 3 || fail "exit $?"
  local conf; conf=$(switch_conf 3)
  assert_contains "$conf" "vt = 3"
  assert_contains "$conf" "switch = true"
  assert_contains "$conf" "runfile = \"$T/run/omarchy-multiuser/greetd-tty3.run\""
  assert_contains "$conf" 'service = "omarchy-mu-login"'
  assert_contains "$conf" 'command = "/usr/share/omarchy-multiuser/greeter/greeter --switch bob"'
  assert_contains "$conf" 'user = "greeter"'
  assert_not_contains "$conf" "initial_session"
  assert_not_contains "$conf" "text_mode"
  assert_eq "$(cat "$(return_file 3)")" 4
  # The first console's configuration is not touched.
  assert_no_file "$(conf)"
}

test_switch_takes_only_the_consoles_kept_for_it() {
  setup
  switch_stubs
  local vt
  for vt in 1 7 0 "" 3x "3 4" ../3; do
    if omarchy-mu-login-select --greetd-switch "$vt" 2>/dev/null; then fail "took console [$vt]"; fi
  done
  [[ -z $(ls "$T/run/omarchy-multiuser" 2>/dev/null) ]] || fail "wrote something"
}

test_switch_writes_down_no_strange_session_to_go_back_to() {
  setup
  switch_stubs
  mkdir -p "$T/run/omarchy-multiuser"
  echo old >"$(return_file 3)"
  ACTIVE_SESSION='4; rm -rf /' omarchy-mu-login-select --greetd-switch 3
  assert_no_file "$(return_file 3)"
}

test_closing_goes_back_to_the_desktop_that_asked() {
  setup
  switch_stubs
  mkdir -p "$T/run/omarchy-multiuser"
  echo 4 >"$(return_file 3)"; : >"$(switch_conf 3)"
  echo tty3 >"$T/active-vt"
  echo '[{"session":"4","user":"owner","seat":"seat0","class":"user","tty":"tty1"},{"session":"9","user":"bob","seat":"seat0","class":"user","tty":"tty2"}]' >"$T/sessions"
  omarchy-mu-greetd-return 3 || fail "exit $?"
  assert_contains "$T/calls" "loginctl activate 4"
  assert_not_contains "$T/calls" chvt
  assert_no_file "$(return_file 3)"
  assert_no_file "$(switch_conf 3)"
}

test_closing_finds_another_desktop_when_the_one_that_asked_is_gone() {
  setup
  switch_stubs
  mkdir -p "$T/run/omarchy-multiuser"
  echo 4 >"$(return_file 3)"
  echo tty3 >"$T/active-vt"
  echo '[{"session":"8","user":"bob","seat":"seat0","class":"user","tty":"tty3"},{"session":"9","user":"bob","seat":"seat0","class":"user","tty":"tty2"}]' >"$T/sessions"
  omarchy-mu-greetd-return 3
  assert_contains "$T/calls" "loginctl activate 9"
  : >"$T/calls"
  echo '[]' >"$T/sessions"
  omarchy-mu-greetd-return 3
  assert_contains "$T/calls" "chvt 1"
}

test_closing_waits_for_a_switch_under_way() {
  setup
  switch_stubs
  mkdir -p "$T/run/omarchy-multiuser"
  echo 4 >"$(return_file 3)"
  echo tty3 >"$T/active-vt"
  echo '[{"session":"4","user":"child","seat":"seat0","class":"user","tty":"tty2"}]' >"$T/sessions"
  # The login screen sent the seat to owner's desktop: the console changes while
  # this waits.
  printf '#!/bin/bash
echo tty1 >"$T/active-vt"
' >"$T/stubs/sleep"
  chmod +x "$T/stubs/sleep"
  omarchy-mu-greetd-return 3
  assert_eq "$(cat "$T/calls")" "" "took the seat back"
}

test_closing_leaves_the_screen_alone_once_someone_went_elsewhere() {
  setup
  switch_stubs
  mkdir -p "$T/run/omarchy-multiuser"
  echo 4 >"$(return_file 3)"
  echo tty2 >"$T/active-vt"
  echo '[{"session":"4","user":"owner","seat":"seat0","class":"user","tty":"tty1"}]' >"$T/sessions"
  omarchy-mu-greetd-return 3
  assert_eq "$(cat "$T/calls")" ""
  assert_no_file "$(return_file 3)"
  if omarchy-mu-greetd-return 1; then fail "took console 1"; fi
}

run_tests
