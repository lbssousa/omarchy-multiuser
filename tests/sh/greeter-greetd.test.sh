#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# greeter/greeter.qml against a fake greetd (tests/greetd/fake-greetd.py): the
# password tried for one account after another, the session started only for the
# one it opens, and nothing for an empty Enter. Quickshell runs it offscreen
# without its windows (Omarchy's Splash.qml needs a compositor), with stand-ins
# for Omarchy's Password, Layouts and SplashColors, and takes the keys over IPC.
# Skipped without quickshell or python.
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

if ! command -v quickshell >/dev/null || ! command -v python3 >/dev/null; then
  echo "# greeter-greetd.test.sh: quickshell or python3 not installed; skipped"
  exit 0
fi

# The greeter as Quickshell will load it: no windows, an IPC target for the test.
setup() {
  ui=$T/ui
  mkdir -p "$ui"
  cp "$REPO"/tests/greetd/*.qml "$REPO"/sddm/omarchy-multiuser/{Password,Power,Strings}.js "$ui/"
  python3 -I - "$REPO/greeter/greeter.qml" "$ui/greeter.qml" <<'PY'
import sys
s = open(sys.argv[1]).read()
cut = s.index("  Variants {\n    model: Quickshell.screens\n\n    Splash")
s = s[:cut] + """  IpcHandler {
    target: "test"
    function type(t: string): void { root.password.append(t) }
    function enter(): void { root.submit() }
    function esc(): void { root.dismiss() }
    function state(): string { return root.phase + " failed=" + root.password.failed }
  }
}
"""
open(sys.argv[2], "w").write(s)
PY
}

# logind, for the greeter's look at the desktops already running: $SESSIONS, and
# each activate noted in $T/activated.
stub_loginctl() {
  mkdir -p "$T/stubs"
  cat >"$T/stubs/loginctl" <<'STUB'
#!/bin/bash
case $1 in
  list-sessions) echo "${SESSIONS:-[]}" ;;
  activate) echo "$2" >>"$T/activated" ;;
esac
STUB
  chmod +x "$T/stubs/loginctl"
  export PATH=$T/stubs:$PATH
}

# greet <password> <last user> [keys...]: one Enter (or the keys given: type:<text>,
# enter, esc) at a greeter offering alice, bob, carol, with carol's password the
# only one greetd takes. Leaves greetd's log in $T/greetd.
greet() {
  local sock=$T/greetd.sock q ready=false
  # Quickshell's IPC sockets live in the runtime dir, which a CI container lacks.
  export XDG_RUNTIME_DIR=$T/runtime
  mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"
  python3 -I "$REPO/tests/greetd/fake-greetd.py" "$sock" carol carol-pw >"$T/greetd" 2>&1 &
  local greetd=$!
  for _ in {1..50}; do [[ -S $sock ]] && break; sleep 0.1; done
  GREETD_SOCK=$sock OMARCHY_GREETER_USER=$2 OMU_GREETER_ACCOUNTS="alice bob carol" \
    QT_QPA_PLATFORM=offscreen WAYLAND_DISPLAY='' quickshell --path "$ui/greeter.qml" >"$T/quickshell" 2>&1 &
  local shell=$!
  # Quickshell files an instance under its display, so the calls look there too.
  q=(env WAYLAND_DISPLAY='' quickshell ipc --path "$ui/greeter.qml" call test)
  for _ in {1..100}; do
    if "${q[@]}" state >/dev/null 2>&1; then ready=true; break; fi
    sleep 0.1
  done
  if ! $ready; then
    kill "$shell" "$greetd" 2>/dev/null
    wait "$shell" "$greetd" 2>/dev/null
    fail "quickshell never answered: $(sed 's/\x1b\[[0-9;]*m//g' "$T/quickshell" | tail -n 8)"
  fi
  if (( $# > 2 )); then
    local key
    for key in "${@:3}"; do
      case $key in
        type:*) "${q[@]}" type "${key#type:}" >/dev/null 2>&1 ;;
        *) "${q[@]}" "$key" >/dev/null 2>&1 ;;
      esac
      sleep 0.3
    done
  else
    "${q[@]}" type "$1" >/dev/null 2>&1
    "${q[@]}" enter >/dev/null 2>&1
  fi
  # Three accounts, a quarter of a second apart, at most.
  sleep 2
  "${q[@]}" state >"$T/state" 2>/dev/null || echo exited >"$T/state"
  kill "$shell" "$greetd" 2>/dev/null
  wait "$shell" "$greetd" 2>/dev/null
  # GREETER_TEST_LOGS=<dir> keeps both sides' output, for a failure.
  [[ -z ${GREETER_TEST_LOGS:-} ]] || cp "$T/greetd" "$T/quickshell" "$T/state" "$GREETER_TEST_LOGS/"
}

sessions() { grep -E '^REQ create_session' "$T/greetd" | awk '{ print $3 }' | paste -sd' ' -; }

test_the_password_finds_its_account_after_the_others() {
  setup
  greet carol-pw bob
  assert_eq "$(sessions)" "bob alice carol"
  assert_eq "$(grep -c '^REQ post_auth_message_response' "$T/greetd")" 3 "one answer per account"
  assert_contains "$T/greetd" "START carol"
  assert_not_contains "$T/greetd" "REFUSED"
  assert_eq "$(cat "$T/state")" exited "the greeter quits once the session starts"
}

test_the_last_login_is_tried_first() {
  setup
  greet carol-pw carol
  assert_eq "$(sessions)" "carol"
  assert_contains "$T/greetd" "START carol"
}

test_a_password_that_is_nobodys_starts_nothing() {
  setup
  greet wrong bob
  assert_eq "$(sessions)" "bob alice carol"
  assert_not_contains "$T/greetd" "START"
  assert_not_contains "$T/greetd" "REQ start_session"
  assert_eq "$(cat "$T/state")" "password failed=true"
}

test_an_empty_enter_tries_nobody() {
  setup
  greet "" bob
  assert_eq "$(sessions)" ""
  assert_eq "$(cat "$T/state")" "password failed=false"
}

CAROL_AT_HER_DESKTOP='[{"session":"7","user":"carol","seat":"seat0","class":"user","tty":"tty3"},{"session":"8","user":"carol","seat":null,"class":"manager","tty":null}]'

test_a_password_whose_desktop_runs_goes_back_to_it() {
  setup
  stub_loginctl
  SESSIONS=$CAROL_AT_HER_DESKTOP greet carol-pw bob
  assert_eq "$(cat "$T/activated" 2>/dev/null)" 7
  assert_not_contains "$T/greetd" "REQ start_session"
  assert_eq "$(tail -n 1 "$T/greetd")" "REQ cancel_session "
  # The first console's login screen stays for the next person.
  assert_eq "$(cat "$T/state")" "password failed=false"
}

test_a_desktop_elsewhere_or_someone_elses_is_no_reason_to_go_back() {
  setup
  stub_loginctl
  SESSIONS='[{"session":"7","user":"bob","seat":"seat0","class":"user","tty":"tty3"},{"session":"9","user":"carol","seat":null,"class":"manager","tty":null}]' \
    greet carol-pw bob
  assert_no_file "$T/activated"
  assert_contains "$T/greetd" "START carol"
}

test_switch_users_login_screen_closes_after_going_back() {
  setup
  stub_loginctl
  SESSIONS=$CAROL_AT_HER_DESKTOP OMU_GREETER_SWITCH=1 greet carol-pw bob
  assert_eq "$(cat "$T/activated" 2>/dev/null)" 7
  assert_eq "$(cat "$T/state")" exited
}

test_escape_closes_switch_users_login_screen_only_when_empty() {
  setup
  OMU_GREETER_SWITCH=1 greet "" bob type:abc esc
  assert_eq "$(cat "$T/state")" "password failed=false" "Escape with text clears it"
  OMU_GREETER_SWITCH=1 greet "" bob esc
  assert_eq "$(cat "$T/state")" exited
  greet "" bob esc
  assert_eq "$(cat "$T/state")" "password failed=false" "the first console's stays"
}

run_tests
