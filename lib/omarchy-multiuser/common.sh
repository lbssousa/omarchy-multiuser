# shellcheck shell=bash
# Shared by the omarchy-mu-* commands. Every system path goes through
# $OMU_ROOT (empty in production) so the tests can run against a fake tree.

# A helper started as root through sudo/pkexec, or by PAM (omarchy-mu-login-match),
# must not take paths or a PATH from its caller (sudo's env_reset already drops
# them; this is the backstop). The tests set OMU_ROOT as a normal user.
if (( EUID == 0 )) && [[ -n ${SUDO_USER:-}${PKEXEC_UID:-}${PAM_TYPE:-} ]]; then
  unset "${!OMU_@}"
  export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin
fi

OMU_ROOT=${OMU_ROOT:-}
OMU_SHARE=${OMU_SHARE:-/usr/share/omarchy-multiuser}
OMU_FIDO2_AUTHFILE=${OMU_FIDO2_AUTHFILE:-$OMU_ROOT/etc/fido2/fido2}
OMU_FPRINT_DIR=${OMU_FPRINT_DIR:-$OMU_ROOT/var/lib/fprint}
OMU_PAM_DIR=${OMU_PAM_DIR:-$OMU_ROOT/etc/pam.d}
OMU_SDDM_CONF_DIR=${OMU_SDDM_CONF_DIR:-$OMU_ROOT/etc/sddm.conf.d}
# Where omarchy-mu-login-select named whoever unlocked the disk, up to 0.11.0.
# Removed at every SDDM start, for machines upgraded from then.
OMU_SDDM_AUTOLOGIN=${OMU_SDDM_AUTOLOGIN:-$OMU_SDDM_CONF_DIR/zzz-omarchy-mu-autologin.conf}
# SDDM's own record of the last login, which the greeter reads as lastUser.
OMU_SDDM_STATE=${OMU_SDDM_STATE:-$OMU_ROOT/var/lib/sddm/state.conf}
# The one-time pass omarchy-mu-login-select leaves for whoever unlocked the
# disk, and omarchy-mu-login-once takes at the login screen: "user boot-id
# seconds". Root's alone, in a directory only root writes.
OMU_LOGIN_TICKET=${OMU_LOGIN_TICKET:-$OMU_ROOT/run/omarchy-multiuser/login-once}
OMU_LOGIN_TICKET_TTL=${OMU_LOGIN_TICKET_TTL:-60}
OMU_BOOT_ID=${OMU_BOOT_ID:-$OMU_ROOT/proc/sys/kernel/random/boot_id}
OMU_PROC=${OMU_PROC:-$OMU_ROOT/proc}
# Notes omarchy-mu-login-unlock leaves in greetd's auth stack for its account
# stack, one per attempt, named after greetd's worker. Root's alone.
OMU_LOGIN_AUTH_DIR=${OMU_LOGIN_AUTH_DIR:-$OMU_ROOT/run/omarchy-multiuser/authenticated}
OMU_SDDM_THEMES=${OMU_SDDM_THEMES:-$OMU_ROOT/usr/share/sddm/themes}
# greetd (Omarchy after 4.6): the configuration omarchy-mu-login-select writes at
# every greetd start, which our greetd.service drop-in runs it with, in place of
# Omarchy's own /etc/greetd/config.toml (omarchy-system-login's, for one person).
OMU_GREETD_CONFIG=${OMU_GREETD_CONFIG:-$OMU_ROOT/run/omarchy-multiuser/greetd.toml}
OMU_GREETD_ETC_CONFIG=${OMU_GREETD_ETC_CONFIG:-$OMU_ROOT/etc/greetd/config.toml}
# Omarchy's login screen and desktop session, as greetd runs them. They go into
# greetd's configuration as they are, so they are never under $OMU_ROOT.
OMU_SPLASH=${OMU_SPLASH:-/usr/share/omarchy/default/splash}
# Left by omarchy-mu-console-paint once the console's framebuffer holds the login
# screen's color: greeter/greeter and uwsm/env.d name the same file.
OMU_CONSOLE_PAINTED=${OMU_CONSOLE_PAINTED:-$OMU_ROOT/run/omarchy-multiuser/console-painted}
# Our login screen (greeter/), which finds the account by its password.
OMU_GREETER=${OMU_GREETER:-/usr/share/omarchy-multiuser/greeter/greeter}
# The display manager systemd starts (display-manager.service links to it).
OMU_DISPLAY_MANAGER_LINK=${OMU_DISPLAY_MANAGER_LINK:-$OMU_ROOT/etc/systemd/system/display-manager.service}
# greetd runs one session at a time, so Switch user starts another greetd on a
# console of its own (omarchy-mu-greetd@<vt>.service), one of these.
OMU_SWITCH_VTS=${OMU_SWITCH_VTS:-2 3 4 5 6}
# Which console the kernel shows, for omarchy-mu-greetd-return.
OMU_ACTIVE_VT=${OMU_ACTIVE_VT:-$OMU_ROOT/sys/class/tty/tty0/active}
OMU_STATE_DIR=${OMU_STATE_DIR:-$OMU_ROOT/var/lib/omarchy-multiuser}
# Who logged in last through greetd (omarchy-mu-login-last), whom the login
# screen tries first; SDDM kept its own in state.conf.
OMU_LAST_USER=${OMU_LAST_USER:-$OMU_STATE_DIR/last-user}
OMU_LOCK_DIR=${OMU_LOCK_DIR:-$OMU_ROOT/run/lock}
OMU_SUDOERS_DIR=${OMU_SUDOERS_DIR:-$OMU_ROOT/etc/sudoers.d}
OMU_HOME_DIR=${OMU_HOME_DIR:-$OMU_ROOT/home}
OMU_LOGIN_DEFS=${OMU_LOGIN_DEFS:-$OMU_ROOT/etc/login.defs}
OMU_SHADOW=${OMU_SHADOW:-$OMU_ROOT/etc/shadow}
OMU_UPSTREAM_BIN=${OMU_UPSTREAM_BIN:-$OMU_ROOT/usr/bin}
OMU_UPSTREAM_USERS_DIR=${OMU_UPSTREAM_USERS_DIR:-$OMU_ROOT/etc/omarchy/users}
OMU_ADMIN_GROUP=${OMU_ADMIN_GROUP:-wheel}
OMU_USERS_GROUP=${OMU_USERS_GROUP:-omarchy-users}
# Children are limited accounts (omarchy-users) also in omarchy-child, as in Omarchy's PR.
OMU_CHILD_GROUP=${OMU_CHILD_GROUP:-omarchy-child}
# shellcheck disable=SC2034  # used by the scripts that source this
OMU_THEME=omarchy-multiuser

# omu_upstream_users — Omarchy ships its own Setup › Users (PR #16920): its root
# helper and the SDDM step that picks the automatic login. From then on, the disk
# key slots, the login screen and the automatic login are Omarchy's, and this
# package steps aside for them (omarchy-mu-handoff).
omu_upstream_users() {
  [[ -x $OMU_UPSTREAM_BIN/omarchy-user-helper && -x $OMU_UPSTREAM_BIN/omarchy-login-select ]]
}

omu_die() {
  echo -e "\e[31m$*\e[0m" >&2
  exit 1
}

omu_info() {
  echo -e "\e[32m$*\e[0m"
}

# A check through grep reads its list as `grep -q ... < <(list)`, never
# `list | grep -q`: grep stops at the first match (with >/dev/null too), and
# under pipefail a list cut short by that turns a match into a failure.

# omu_is_admin [user] — member of the admin group (wheel). With a user, the
# account as configured; without one, this session's groups, which are what
# sudo goes by: a change to wheel takes effect at the next login for both.
omu_is_admin() {
  grep -qx "$OMU_ADMIN_GROUP" < <(
    if (( $# )); then
      id -nG "$1" 2>/dev/null
    else
      id -nG
    fi | tr ' ' '\n'
  )
}

# Human accounts SDDM would list: uid 1000..59999 with a login shell.
omu_human_users() {
  getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/ { print $1 }'
}

# omu_role <user> — admin (wheel), child (omarchy-child) or limited.
omu_role() {
  if omu_is_admin "$1"; then
    echo admin
  elif omu_in_group "$1" "$OMU_CHILD_GROUP"; then
    echo child
  else
    echo limited
  fi
}

# The human accounts that are administrators, one per line. A wheel member
# with no login doesn't count as someone left to administer the machine.
omu_admins() {
  local user
  while read -r user; do
    if omu_is_admin "$user"; then
      echo "$user"
    fi
  done < <(omu_human_users)
}

# omu_has_programs <user> — anything running as them, in a session or not
# (cron, su, a lingering user manager). userdel refuses while there is.
omu_has_programs() {
  pgrep -u "$1" >/dev/null
}

_omu_programs_end() {
  local _
  for _ in {1..10}; do
    omu_has_programs "$1" || return 0
    sleep 0.5
  done
  return 1
}

# Whether loginctl lists a session matching the jq filter on the first console.
_omu_first_console_has() {
  local sessions
  sessions=$(loginctl list-sessions --json=short 2>/dev/null) || return 1
  jq -e --arg user "${2:-}" "any(.[]; .tty == \"tty1\" and ($1))" <<<"$sessions" >/dev/null 2>&1
}

# SDDM takes the end of a desktop it logged in automatically, when it is forced,
# for a crash and shows nothing more on the first console until it is asked.
# Asking also switches to that console, and that stays: a greeter whose console is
# taken back before its compositor has set up the screen stays dark for good, and
# how long that takes depends on the graphics card.
_omu_login_screen_back() {
  local active="" _
  [[ ! -r $OMU_ROOT/sys/class/tty/tty0/active ]] || active=$(<"$OMU_ROOT/sys/class/tty/tty0/active")
  for _ in {1..10}; do
    _omu_first_console_has '.class != "greeter"' || break
    sleep 0.5
  done
  sudo busctl call org.freedesktop.DisplayManager /org/freedesktop/DisplayManager/Seat0 \
    org.freedesktop.DisplayManager.Seat SwitchToGreeter >/dev/null 2>&1 || return 1
  [[ $active != tty[0-9]* || $active == tty1 ]] ||
    echo "The login screen takes over the screen. To come back here: Ctrl+Alt+F${active#tty}."
  for _ in {1..20}; do
    _omu_first_console_has '.class == "greeter"' && return 0
    sleep 0.5
  done
  return 1
}

# omu_sign_out <user> — end their sessions, then whatever outlives them, and bring
# back the login screen if their desktop was on the first console. Fails when
# something is still running.
omu_sign_out() {
  local on_first_console=false status=0
  # shellcheck disable=SC2016  # $user is jq's
  _omu_first_console_has '.user == $user' "$1" && on_first_console=true
  sudo loginctl terminate-user "$1" 2>/dev/null || true
  if ! _omu_programs_end "$1"; then
    sudo pkill -KILL -u "$1" || true
    _omu_programs_end "$1" || status=$?
  fi
  if $on_first_console && ! _omu_login_screen_back; then
    echo "Warning: the login screen didn't come back on the first console. Reboot, or run: sudo systemctl restart sddm (it ends every open desktop)." >&2
  fi
  return "$status"
}

# SDDM 0.21 starts a new greeter on the first console. An automatic login's
# desktop holds that console, so the greeter fails there and leaves the desktop
# dark with no way back. A normal login's desktop has a console of its own, and
# an earlier greeter on the first one can be gone back to. Not knowing counts as
# held: the cost of a wrong yes is a dark screen, of a wrong no a missing entry.
omu_first_console_free() {
  local sessions
  sessions=$(loginctl list-sessions --json=short 2>/dev/null) || return 1
  jq -e 'all(.[]; .tty != "tty1" or .class == "greeter")' <<<"$sessions" >/dev/null 2>&1
}

# omu_display_manager — greetd or sddm, the one systemd starts (empty if neither).
omu_display_manager() {
  local unit
  unit=$(readlink "$OMU_DISPLAY_MANAGER_LINK" 2>/dev/null) || return 0
  unit=${unit##*/}
  case ${unit%.service} in
    greetd | sddm) echo "${unit%.service}" ;;
  esac
}

# omu_greeter_session — a login screen already running on this seat (a greeter
# session), to go back to rather than start another.
omu_greeter_session() {
  loginctl list-sessions --json=short 2>/dev/null |
    jq -r 'first(.[] | select(.class == "greeter" and .seat == "seat0") | .session) // empty' 2>/dev/null
}

# omu_free_vt — the first of $OMU_SWITCH_VTS with no session and no switch login
# screen of ours on it; fails when every one is taken or the sessions can't be read.
omu_free_vt() {
  local sessions vt
  sessions=$(loginctl list-sessions --json=short 2>/dev/null) || return 1
  jq -e 'type == "array"' <<<"$sessions" >/dev/null 2>&1 || return 1
  for vt in $OMU_SWITCH_VTS; do
    jq -e --arg tty "tty$vt" 'any(.[]; .tty == $tty)' <<<"$sessions" >/dev/null && continue
    systemctl is-active --quiet "omarchy-mu-greetd@$vt.service" 2>/dev/null && continue
    echo "$vt"
    return 0
  done
  return 1
}

# omu_fixed_autologin — /etc/sddm.conf, which outranks every drop-in, names
# someone to log in automatically: the login screen would never show.
omu_fixed_autologin() {
  [[ -f $OMU_ROOT/etc/sddm.conf ]] || return 1
  awk '/^\[/ { section = $0 }
    section == "[Autologin]" && /^[ \t]*User[ \t]*=[ \t]*[^ \t]/ { found = 1 }
    END { exit !found }' "$OMU_ROOT/etc/sddm.conf"
}

# omu_ask_new_password <header> — prints the password, asked twice until both match.
omu_ask_new_password() {
  local first second
  while :; do
    first=$(gum input --password --header "$1") || return 1
    second=$(gum input --password --header "$1, again") || return 1
    [[ $first != "$second" ]] || break
    echo "The passwords don't match." >&2
  done
  printf '%s' "$first"
}

# omu_atomic_write <dest> <mode> — stdin to a sibling temp file, then rename,
# so readers never see a half-written file and a symlink at <dest> is
# replaced rather than followed.
omu_atomic_write() {
  local dest=$1 mode=$2 tmp
  tmp=$(mktemp "$dest.new.XXXXXX")
  if ! cat >"$tmp"; then
    rm -f -- "$tmp"
    return 1
  fi
  chmod "$mode" "$tmp"
  mv -Tf -- "$tmp" "$dest"
}

# omu_with_lock <name> <command...> — serialize writers of a shared file.
omu_with_lock() {
  local name=$1
  shift
  mkdir -p "$OMU_LOCK_DIR"
  (
    flock -w 30 9 || omu_die "Timed out waiting for the $name lock."
    "$@"
  ) 9>"$OMU_LOCK_DIR/omarchy-mu-$name.lock"
}

# omu_hold_lock <name> — hold a machine-wide lock until this process ends,
# or fail at once when someone else holds it. The files come from tmpfiles.d
# (root:wheel 0640), so only administrators can open them, and opening them
# read-only means one administrator can't create them under their own name
# and keep the others out. Children inherit the descriptor (sudo closes it);
# close it ({OMU_LOCK_FD}<&-) for anything that may outlive the command.
omu_hold_lock() {
  local file=$OMU_LOCK_DIR/omarchy-mu-$1.lock
  [[ -f $file ]] || omu_die "Missing $file; run: sudo systemd-tmpfiles --create omarchy-multiuser.conf"
  exec {OMU_LOCK_FD}<"$file" || omu_die "Can't open $file (administrators only)."
  flock -n "$OMU_LOCK_FD"
}

_omu_login_def() {
  local value
  value=$(awk -v k="$1" '$1 == k { print $2 }' "$OMU_LOGIN_DEFS" 2>/dev/null | tail -1)
  echo "${value:-$2}"
}

# The lowest UID in UID_MIN..UID_MAX that no account has and that owns
# nothing directly under /home, so a home kept by `userdel` (--keep-home)
# never passes to the next account created.
omu_free_uid() {
  local min max uid
  min=$(_omu_login_def UID_MIN 1000)
  max=$(_omu_login_def UID_MAX 60000)
  declare -A taken=()
  while read -r uid; do taken[$uid]=1; done < <(
    getent passwd | cut -d: -f3
    find "$OMU_HOME_DIR" -mindepth 1 -maxdepth 1 -printf '%U\n' 2>/dev/null
  )
  for ((uid = min; uid <= max; uid++)); do
    [[ -n ${taken[$uid]:-} ]] || { echo "$uid"; return 0; }
  done
  return 1
}

# omu_group_members <group> — its listed members, one per line.
omu_group_members() {
  getent group "$1" | cut -d: -f4 | tr ',' '\n' | grep . || true
}

# omu_in_group <user> <group> — a listed member, or through the primary group.
omu_in_group() {
  local group gid
  grep -qx -- "$1" < <(omu_group_members "$2") && return 0
  group=$(getent group "$2") || return 1
  gid=$(getent passwd "$1" | cut -d: -f4)
  [[ -n $gid && $gid == "$(cut -d: -f3 <<<"$group")" ]]
}

# --- Sudo grants -----------------------------------------------------------------

# omu_ensure_wheel_sudo — write %wheel ALL=(ALL:ALL) ALL (00-omarchy-wheel, what
# omarchy-provision-owner writes) when it is missing: an ISO install grants the
# owner sudo by name only, and a second administrator would get none.
#
# omu_drop_grants <user> [uid] — delete what gives <user> sudo outside wheel: the
# installer's NN_<user> grant and omarchy-sudo-passwordless' 99-omarchy-*nopasswd-<uid>
# rules, which name the UID and would pass to the next account given it; then warn
# about other sudoers rules naming <user>. The uid is for an account already gone.

omu_ensure_wheel_sudo() {
  local file=$OMU_SUDOERS_DIR/00-omarchy-wheel
  [[ -f $file ]] && return 0
  echo "%$OMU_ADMIN_GROUP ALL=(ALL:ALL) ALL" | omu_atomic_write "$file" 440
  if [[ -z $OMU_ROOT ]] && ! visudo -cqf "$file"; then
    rm -f -- "$file"
    omu_die "visudo rejected $file; not granting $OMU_ADMIN_GROUP sudo."
  fi
  echo "Administrators ($OMU_ADMIN_GROUP) can now use sudo."
}

# The rule archinstall writes for its users, alone in NN_<user>.
_omu_installer_grant() {
  local file=$1 user=$2 rules
  rules=$(grep -vE '^[[:space:]]*(#|$)' "$file") || return 1
  [[ $rules == "$user ALL=(ALL) ALL" || $rules == "$user ALL=(ALL:ALL) ALL" ]]
}

omu_drop_grants() {
  local user=$1 uid=${2:-} file
  [[ -n $uid ]] || uid=$(getent passwd "$user" | cut -d: -f3)
  [[ -n $uid ]] || omu_die "No such user: $user"

  for file in "$OMU_SUDOERS_DIR"/[0-9][0-9]_"$user"; do
    [[ -f $file ]] || continue
    if _omu_installer_grant "$file" "$user"; then
      rm -f -- "$file"
      echo "Removed the installer's sudo grant for $user (${file##*/})."
    fi
  done
  for file in "$OMU_SUDOERS_DIR/99-omarchy-nopasswd-$uid" "$OMU_SUDOERS_DIR/99-omarchy-permanent-nopasswd-$uid"; do
    if [[ -e $file || -L $file ]]; then
      rm -f -- "$file"
      echo "Removed $user's passwordless sudo (${file##*/})."
    fi
  done

  for file in "$OMU_SUDOERS_DIR"/* "$OMU_ROOT/etc/sudoers"; do
    [[ -f $file ]] || continue
    if grep -qwF -- "$user" < <(grep -vE '^[[:space:]]*#' "$file"); then
      echo "Warning: ${file#"$OMU_ROOT"} still names $user; check it with visudo." >&2
    fi
  done
}
