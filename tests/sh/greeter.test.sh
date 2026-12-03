#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# shellcheck disable=SC2016  # the stubs' code runs in the stubs, not in this shell
# greeter/greeter, the login screen greetd runs: what it hands Hyprland and the
# QML (the accounts, the power keys) and the directory it runs the QML from,
# with Hyprland, systemd-cat and busctl as stubs.
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
# shellcheck source=user-stubs.sh
source "$(dirname "$0")/user-stubs.sh"

setup() {
  user_stubs
  printf 'root:x:0:0::/root:/bin/bash\nowner:x:1000:1000::/home/owner:/bin/bash\nbob:x:1001:1001::/home/bob:/bin/bash\ngreeter:x:964:964::/var/lib/greeter:/usr/bin/nologin\nshut:x:1002:1002::/home/shut:/usr/bin/false\n' >"$T/etc/passwd"
  # Omarchy's splash, as the greeter reads it.
  export OMU_SPLASH=$T/splash
  mkdir -p "$OMU_SPLASH/ui" "$T/runtime"
  for f in Splash Password Layouts Logo greeter shell; do echo "// $f" >"$OMU_SPLASH/ui/$f.qml"; done
  printf '#!/bin/bash\necho XKBLAYOUT=us,br\necho XKBVARIANT=,abnt2\n' >"$OMU_SPLASH/layouts"
  printf '#!/bin/bash\necho "upstream greeter $*" >"$T/exec"\n' >"$OMU_SPLASH/greeter"
  chmod +x "$OMU_SPLASH/layouts" "$OMU_SPLASH/greeter"
  # Our greeter as installed: the script, its Lua and QML, and the shared helpers.
  mkdir -p "$T/share/greeter"
  cp "$REPO/greeter/greeter" "$REPO/greeter/greeter.lua" "$REPO/greeter/greeter.qml" "$T/share/greeter/"
  cp "$REPO"/sddm/omarchy-multiuser/{Password,Power,Strings}.js "$T/share/greeter/"
  export XDG_RUNTIME_DIR=$T/runtime
  export OMU_GREETER_OVERRIDES=$T/etc/greeter.d
  unset XDG_VTNR AQ_SPLASH_ADOPT
  export OMU_CONSOLE_PAINTED=$T/run/console-painted OMU_SPLASH_ADOPT=$T/run/adopt
  # Hyprland notes what it was given; systemd-cat just runs it.
  printf '#!/bin/bash\nshift\nexec "$@"\n' >"$T/stubs/systemd-cat"
  cat >"$T/stubs/Hyprland" <<'STUB'
#!/bin/bash
{
  echo "args=$*"
  env | grep -E '^(OMARCHY_GREETER_USER|OMU_GREETER_[A-Z]+|AQ_SPLASH_ADOPT|OMARCHY_SPLASH_XKB[A-Z]+)=' | sort
} >"$T/exec"
STUB
  # logind can do all but hibernate.
  cat >"$T/stubs/busctl" <<'STUB'
#!/bin/bash
case ${*: -1} in
  CanHibernate) echo 's "na"' ;;
  CanReboot) echo 's "challenge"' ;;
  *) echo 's "yes"' ;;
esac
STUB
  chmod +x "$T/stubs/systemd-cat" "$T/stubs/Hyprland" "$T/stubs/busctl"
}

greet() { "$T/share/greeter/greeter" "$@" || fail "exit $?"; }

test_it_hands_the_accounts_and_power_keys_on() {
  setup
  greet bob
  assert_contains "$T/exec" "args=--config $T/share/greeter/greeter.lua"
  assert_contains "$T/exec" "OMARCHY_GREETER_USER=bob"
  assert_contains "$T/exec" "OMU_GREETER_ACCOUNTS=owner bob"
  assert_contains "$T/exec" "OMU_GREETER_POWER=suspend reboot powerOff"
  assert_contains "$T/exec" "OMU_GREETER_QML=$T/runtime/omarchy-mu-greeter-1/greeter.qml"
  assert_contains "$T/exec" "OMARCHY_SPLASH_XKBLAYOUT=us,br"
}

test_an_account_that_is_gone_is_not_named() {
  setup
  greet nobody-here
  assert_contains "$T/exec" "OMARCHY_GREETER_USER="
  assert_not_contains "$T/exec" "OMARCHY_GREETER_USER=nobody"
}

test_the_qml_runs_from_copies_of_omarchys_window_and_ours() {
  setup
  mkdir -p "$T/runtime/omarchy-mu-greeter-1"; : >"$T/runtime/omarchy-mu-greeter-1/stale.qml"
  greet owner
  local ui=$T/runtime/omarchy-mu-greeter-1
  for f in Splash.qml Password.qml Layouts.qml Logo.qml Password.js Power.js Strings.js; do
    assert_file "$ui/$f"
    [[ ! -L $ui/$f ]] || fail "$f is a link"
  done
  assert_no_file "$ui/shell.qml"
  assert_no_file "$ui/stale.qml"
  cmp -s "$ui/greeter.qml" "$REPO/greeter/greeter.qml" || fail "greeter.qml is not ours"
}

test_switch_mode_is_handed_on_and_keeps_to_its_console() {
  setup
  XDG_VTNR=3 greet --switch bob
  assert_contains "$T/exec" "OMU_GREETER_SWITCH=1"
  assert_contains "$T/exec" "OMARCHY_GREETER_USER=bob"
  assert_contains "$T/exec" "OMU_GREETER_QML=$T/runtime/omarchy-mu-greeter-3/greeter.qml"
  greet bob
  assert_contains "$T/exec" "OMU_GREETER_SWITCH="
  assert_not_contains "$T/exec" "OMU_GREETER_SWITCH=1"
}

test_an_administrators_overrides_replace_omarchys_files_but_not_ours() {
  setup
  mkdir -p "$OMU_GREETER_OVERRIDES"
  echo "// bgrt logo" >"$OMU_GREETER_OVERRIDES/Logo.qml"
  echo "png" >"$OMU_GREETER_OVERRIDES/bgrt-logo.png"
  echo "// not ours" >"$OMU_GREETER_OVERRIDES/greeter.qml"
  greet bob
  local ui=$T/runtime/omarchy-mu-greeter-1
  assert_eq "$(cat "$ui/Logo.qml")" "// bgrt logo"
  assert_eq "$(cat "$ui/bgrt-logo.png")" "png"
  assert_eq "$(cat "$ui/Splash.qml")" "// Splash"
  cmp -s "$ui/greeter.qml" "$REPO/greeter/greeter.qml" || fail "greeter.qml was replaced"
}

test_the_overrides_directory_is_handed_to_hyprland() {
  setup
  greet bob
  assert_contains "$T/exec" "OMU_GREETER_OVERRIDES=$OMU_GREETER_OVERRIDES"
  unset OMU_GREETER_OVERRIDES
  greet bob
  assert_contains "$T/exec" "OMU_GREETER_OVERRIDES=/etc/omarchy-multiuser/greeter.d"
}

test_without_overrides_omarchys_files_are_used_as_they_are() {
  setup
  greet bob
  assert_eq "$(cat "$T/runtime/omarchy-mu-greeter-1/Logo.qml")" "// Logo"
}

test_a_painted_console_is_taken_over_but_not_by_switch_user() {
  setup
  greet bob
  assert_not_contains "$T/exec" "AQ_SPLASH_ADOPT"
  mkdir -p "$T/run"
  : >"$OMU_CONSOLE_PAINTED"
  greet bob
  assert_contains "$T/exec" "AQ_SPLASH_ADOPT=1"
  greet --switch bob
  assert_not_contains "$T/exec" "AQ_SPLASH_ADOPT"
}

test_without_omarchys_window_omarchys_greeter_runs() {
  setup
  rm "$OMU_SPLASH/ui/Splash.qml"
  greet bob
  assert_eq "$(cat "$T/exec")" "upstream greeter bob"
}

run_tests
