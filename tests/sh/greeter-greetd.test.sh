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
    function state(): string { return root.phase + " failed=" + root.password.failed }
  }
}
"""
open(sys.argv[2], "w").write(s)
PY
}

# greet <password> <last user>: one Enter at a greeter offering alice, bob, carol,
# with carol's password the only one greetd takes. Leaves greetd's log in $T/greetd.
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
  "${q[@]}" type "$1" >/dev/null 2>&1
  "${q[@]}" enter >/dev/null 2>&1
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

run_tests
