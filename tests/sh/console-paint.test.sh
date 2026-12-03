#!/bin/bash
# shellcheck disable=SC2031  # $T is set by run_tests in the subshell each test runs in
# shellcheck disable=SC2016  # a color that tries to be code stays as written
# omarchy-mu-console-paint against a fake sysfs, with files for framebuffers.
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"

# framebuffer <name> <bpp> <stride> <width,height>, holding an old picture.
framebuffer() {
  mkdir -p "$T/sys/class/graphics/$1" "$T/dev"
  echo "$2" >"$T/sys/class/graphics/$1/bits_per_pixel"
  echo "$3" >"$T/sys/class/graphics/$1/stride"
  echo "$4" >"$T/sys/class/graphics/$1/virtual_size"
  head -c $(( $3 * ${4#*,} )) /dev/zero | tr '\0' 'x' >"$T/dev/$1"
}

colors() {
  mkdir -p "$T/var/lib/omarchy/login"
  printf '%s\n' "$@" >"$T/var/lib/omarchy/login/colors"
}

pixels() { od -An -v -tx1 -w4 "$T/dev/$1" | sort | uniq -c | awk '{ $1 = $1; print }'; }
marker() { echo "$T/run/omarchy-multiuser/console-painted"; }
paint() { omarchy-mu-console-paint || fail "exit $?"; }

test_it_fills_the_whole_framebuffer_with_the_login_background() {
  framebuffer fb0 32 48 10,7
  colors 'background=#1a1814' 'foreground=#f0ddd0'
  paint
  assert_eq "$(pixels fb0)" "84 14 18 1a 00"
  assert_eq "$(stat -c %s "$T/dev/fb0")" 336 "its size kept"
  assert_file "$(marker)"
}

test_without_the_themes_colors_omarchys_default_is_used() {
  framebuffer fb0 32 16 4,2
  paint
  assert_eq "$(pixels fb0)" "8 26 1b 1a 00"
}

test_a_color_that_is_not_one_is_ignored() {
  framebuffer fb0 32 16 4,2
  colors 'background=$(reboot)'
  paint
  assert_eq "$(pixels fb0)" "8 26 1b 1a 00"
}

test_every_32_bit_framebuffer_is_painted_and_others_left_alone() {
  framebuffer fb0 32 16 4,2
  framebuffer fb1 16 8 4,2
  framebuffer fb2 32 16 4,1
  paint
  assert_eq "$(pixels fb2)" "4 26 1b 1a 00"
  assert_eq "$(pixels fb1)" "4 78 78 78 78"
  assert_file "$(marker)"
}

test_with_nothing_painted_nothing_is_said() {
  mkdir -p "$(dirname "$(marker)")"
  : >"$(marker)"
  paint
  assert_no_file "$(marker)"
  framebuffer fb0 16 8 4,2
  paint
  assert_no_file "$(marker)"
}

test_a_framebuffer_that_cant_be_written_says_nothing() {
  framebuffer fb0 32 16 4,2
  framebuffer fb1 32 16 4,2
  rm "$T/dev/fb1"
  mkdir "$T/dev/fb1"
  omarchy-mu-console-paint 2>"$T/err" || fail "exit $?"
  assert_contains "$T/err" "couldn't paint"
  assert_no_file "$(marker)"
}

test_the_desktop_and_the_login_screen_look_where_it_writes() {
  local path=/run/omarchy-multiuser/console-painted
  assert_contains "$REPO/uwsm/env.d/20-omarchy-multiuser" "$path"
  assert_contains "$REPO/greeter/greeter" "$path"
  assert_contains "$REPO/lib/omarchy-multiuser/common.sh" "$path"
}

run_tests
