# Changelog

## Unreleased

- **The lock screen reacts the moment a finger touches the reader**, from
  Omarchy's `quattro` (omacom/omarchy#19537): "Checking…" in the field and a
  pulsing icon while the reader matches, a red dip for each finger it rejects,
  and no idle blank under the finger. A touch on a dark screen wakes it only
  when this session is the one on screen: the reader is shared, and the finger
  may be the next user's, at the login screen or in their own session.

## 0.22.1 (2026-12-19)

- **The login screen of *Switch user* takes the administrator's
  `greeter.d/hyprland.lua` again** (a monitor rule pinning the scale, say). Its
  console's start left before opening `/etc/omarchy-multiuser` to the greeter
  user, which got "Permission denied" and Hyprland's own scale. A tmpfiles.d
  rule also opens it at every boot and update, whatever closed it since.

## 0.22.0 (2026-12-19)

- ***System › Switch User* goes straight to the login screen**, as the lock
  screen's Switch user does, instead of asking whom to switch to first. The
  password typed there finds the account and goes back to its desktop, unlocked,
  under SDDM and greetd alike. `omarchy-mu-user-switch <user>` still goes
  straight to that person's desktop, where their lock also takes a fingerprint.

## 0.21.0 (2026-12-19)

- Resynced with Omarchy's `quattro` (the release after 4.6.1). Its
  `omarchy-update` asks for the password again when the update's
  authorization runs out, pauses the keyring's WKD sync while packages
  install, and `omarchy-migrate` re-authorizes before migrating; administrators
  get them unchanged through `omarchy-mu-update`. *Reboot into Tiny* (Ctrl on
  Reboot) stays everyone's: Tiny is each person's own, armed in their home
  and taken at their own login, and Reboot was already open to all.
- Follows Omarchy's `omarchy-security-*` commands, which replace the
  `omarchy-setup-security-*` and `omarchy-remove-security-*` ones the per-user
  forks started from (omacom/omarchy#21459). Setup and removal work as before;
  the `omarchy-mu-*` commands keep their names.
- *Allow SSH Logins* and *Stop SSH Logins*, where that release moves the SSH
  server's entries (*Setup › Security › SSH*), are administrators' entries. The
  rest of the submenu, each person's own SSH keys, is everyone's.
- *Setup › Security › TPM*, new in that release (omacom/omarchy#22220), is an
  administrators' entry and runs `omarchy-mu-security-tpm`. Turning TPM2 disk
  unlock on replaces every password on the system disk with a single one, so it
  is refused with more than one person, or once accounts have their own keys.
  Turning it off works as in Omarchy. `omarchy security tpm` in a terminal is
  still Omarchy's own and doesn't refuse.
- Adding a person, or changing a password, on a disk bound to the TPM says to
  turn TPM2 disk unlock off first. It used to suggest `omarchy-drive-password`,
  which doesn't help there.
- Fixed: turning Omarchy's TPM2 disk unlock on and off again in a terminal, with
  more than one person, could start the computer in someone else's desktop. It
  rearranges the disk's key slots, so one person's password could end up in the
  slot recorded as another's. The computer now shows the login screen when a
  recorded slot is gone from the disk, and *Setup › Security › TPM* drops the
  records of slots that are gone before it turns TPM2 unlock off.
- In a Tiny session, which has no shell, the per-login upkeep
  (`omarchy-mu-login`: menu entries, update icon, lock screen, fingerprint
  invitation) waits for the next full login.

## 0.20.0 (2026-12-19)

- **Coming back through greetd's login screen asks for the password once.** A
  password whose owner already has a desktop went back to it, and that
  desktop's lock asked for the password again, since the login screen's
  `greeter` user can't unlock someone else's session. Now root unlocks it from
  greetd's PAM stack (`omarchy-mu-login-unlock`, in `/etc/pam.d/omarchy-mu-login`),
  as SDDM did: only for an attempt that authenticated with the right password,
  never for the automatic login, and the lock still opens only after it was
  left through Switch user and once its session is back on screen. Suggested by
  dcoffline in omacom/omarchy#532.
- Fixed: checks that look someone up in a list (is this a person's account, an
  administrator, a member of the group) could miss a match near the top of a
  long one. `grep` stops at the first match, and under `pipefail` the list
  command it cut short made the check fail. In the worst case, taking away
  someone's administrator rights didn't warn that a sudoers file still names
  them. The other checks refused someone valid, or skipped a step. No
  ordinary machine's lists are long enough to make it likely. Found by
  shellcheck 0.12 (SC2337).

## 0.19.2 (2026-12-06)

- Fixed: the lock screen answered each password prompt twice, and the spare
  answer was read as the reply to the next prompt. A PAM module that asks
  again after a wrong answer (pam_himmelblau's Hello PIN, say) had one typo
  replayed until its retry limit locked it. Each prompt now gets one answer,
  and a prompt asked again in the same attempt fails it; on a child's account
  that attempt still goes on to the administrator's-password check
  (omacom/omarchy#22053).

## 0.19.1 (2026-12-05)

- Resynced with Omarchy 4.6.0-rc4. Its guided *Setup > Security > Secure Boot*,
  which takes over moving the machine to systemd-boot from *Update > Secure
  Bootloader*, is an administrators' entry.
- Removing Xbox controller support stays an administrators' entry now that
  Omarchy installs the prebuilt `xpadneo` driver, not only `xpadneo-dkms`.

## 0.19.0 (2026-12-02)

- **No maker's logo between the login screen and the desktop** (greetd): the
  console's framebuffer, which the kernel shows between two compositors and
  which after a quiet boot still holds the firmware's picture, is filled with
  the login screen's background color (`omarchy-mu-console-paint`), and the
  login screen's and the desktop's Hyprland take that picture over without
  setting the mode again. The screen still blinks as each of them exits. It
  takes effect from the next boot.

## 0.18.3 (2026-12-02)

- Fixed: the greetd login screen couldn't read
  `/etc/omarchy-multiuser/greeter.d/`, so an administrator's files there (a
  monitor rule pinning the scale, say) did nothing. Its parent directory was
  made root's alone; every greetd start now lets others pass through it (`711`),
  without listing it. The records in it stay `600`.

## 0.18.2 (2026-12-02)

- Resynced with Omarchy 4.6.0-rc3. The lock screen fork takes its `lock wake`
  call, which opening the laptop lid now uses: it lights the locked screen and
  resumes the fingerprint reader, here only for the session on screen. Input no
  longer cuts a longer run-up to blanking short, and one that ran out during a
  suspend is taken afresh (omacom/omarchy#21163).
- *Update > Secure Bootloader* and removing the Epic Games Launcher are
  administrators' entries.
- The migration that sets Antigravity CLI's defaults also runs for users
  outside wheel, for their own settings, once an administrator has run it.

## 0.18.1 (2026-12-01)

- Fixed: a test of the greetd greeter ran the host's real `systemctl stop
  omarchy-mu-greetd@<console>.service` (the console the host shows), so it
  failed when `makepkg` ran it from a service (the stop was accepted and the
  login screen closed only at its fallback timer), and could stop a real
  Switch user login screen. It now uses a `systemctl` that refuses, as polkit
  does anyone but the greeter user.

## 0.18.0 (2026-12-01)

- **The login screen's Hyprland takes an administrator's additions**: a
  `hyprland.lua` in `/etc/omarchy-multiuser/greeter.d/` is run after the
  greeter's own settings, for a monitor rule pinning the scale, say. The
  greeter hands the directory on as `OMU_GREETER_OVERRIDES`.

## 0.17.0 (2026-12-01)

- **Needs Omarchy 4.6.0-rc2 or later.** The lock screen fork follows rc2's
  (`shell/lock/`): it shares the desktop's decoded still wallpaper instead of
  decoding its own (omacom/omarchy#20543), which needs rc2's
  `BackgroundMedia.versionPrefix`. It also hands the shell its locked state
  through `publishSessionLocked` (omacom/omarchy#20615, which pauses the media
  scroll while locked), as rc2's own lock does, instead of the shell watching
  `locked` as it does for older clones.
- `upstream/` is Omarchy 4.6.0rc2's, with the greetd login screen's files
  (`default/splash/greeter`, `greeter.lua`, `ui/greeter.qml`) now in
  `upstream/MAP`. `omarchy-update`'s rc2 changes need nothing here:
  `omarchy-mu-update` still runs it for administrators. The SDDM theme's and
  `omarchy-plymouth-set`'s bases, which rc2 no longer ships, stay at 4.6.0rc1
  in `upstream/MAP-sddm`.
- The menu no longer gates *Appearance › Unlock* and *Update › Config ›
  Plymouth* for administrators: rc2 dropped both with Plymouth.
- **The login screen's look can be changed** under greetd: files in
  `/etc/omarchy-multiuser/greeter.d/` replace Omarchy's window files
  (`default/splash/ui/`), a `Logo.qml` for one, at each greeter start. Our
  `greeter.qml` and its helpers stay ours.

## 0.16.0 (2026-11-30)

- **greetd.** Omarchy after 4.6 replaces SDDM with greetd and Plymouth with its
  own boot splash (omacom/omarchy#20404), and its migration switches machines
  over. This release works with either login screen, so nothing changes on 4.6,
  and on greetd it keeps everything the SDDM side does. Tried on a VM moved from
  4.6 to Omarchy's edge channel (`dev/vm/`, new).
  - **Whoever unlocked the disk is logged in.** A `greetd.service` drop-in
    starts greetd with the configuration `omarchy-mu-login-select --greetd`
    writes at every start (`/run/omarchy-multiuser/greetd.toml`), instead of
    Omarchy's `/etc/greetd/config.toml`, which names one person. The owner of
    the key slot that opened the disk, or the one account, gets greetd's
    `[initial_session]`, once a boot; anything unsure shows the login screen.
    The slot is still recorded under the splash, whose prompt runs the same
    `cryptsetup`. Omarchy's own edits to `/etc/greetd/config.toml` don't apply
    while this package is installed.
  - **The login screen finds the account by its password** (`greeter/`):
    Omarchy's own window, with our `greeter.qml` trying the last person to log
    in first (`omarchy-mu-login-last`; SDDM's last user until then), then
    everyone else, one greetd session after another. greetd's sessions run
    under `/etc/pam.d/omarchy-mu-login`, with `omarchy-mu-login-match` first,
    as in SDDM's stack. An empty Enter tries nobody. The power keys F1 to F4
    are along the bottom, Reboot and Shut down asking first; a polkit rule lets
    the `greeter` user's local, active session take them, as SDDM did from root.
    A login screen got back after another console was shown takes the keyboard
    again.
  - **Switch user** gets a console of its own, since greetd runs one session at
    a time: the lock screen and *System › Switch User* start another greetd,
    `omarchy-mu-greetd@<vt>.service`, on the first of ttys 2 to 6 with nobody
    on it. Its login screen closes on Escape or after a minute unused, by having
    its unit stopped, and `omarchy-mu-greetd-return` shows the desktop that
    asked. polkit lets people who log in here start those units, and the
    greeter user stop them, and nothing else.
  - **A password whose owner already has a desktop goes back to it**, from
    either login screen, instead of starting a second one; its lock asks for
    the password again (the greeter user can't unlock someone else's session).
  - **SDDM is no longer a dependency** (Omarchy brings the login screen it
    runs); the SDDM guard and color sync do nothing under greetd; installing
    and removing follow whichever runs.
- **Setup › Security › Passwordless Login** (Omarchy after 4.6) is for
  administrators. Its disk key opens the login screen here, not anyone's
  desktop, but it is the whole machine's call.
- Works around Quickshell before 5c4f4c714, which takes greetd's answer to a
  cancel for the next session's, and greetd answering a cancel after a failed
  attempt with an error.

## 0.15.2 (2026-11-29)

- **The lock screen shakes its field on a wrong password**, as Omarchy's own
  lock does since omacom/omarchy#20682: four swings that die down over 250ms,
  none when Hyprland's animations are off. Ported word for word into the forked
  `LockView.qml`; `upstream/` stays on 4.6.0rc1 until the next refresh.

## 0.15.1 (2026-11-27)

- **The package builds on Omarchy 4.6.** A test of the boot image rebuild
  expected Limine's `limine-mkinitcpio` with `/usr/bin` on its PATH, but 4.6
  ships `/usr/bin/omarchy-boot-rebuild`, which is rightly preferred, so
  `makepkg`'s `check()` failed and nothing was installed. The test now looks
  only at its own fake commands. Nothing else changes.

## 0.15.0 (2026-11-27)

- **A migration that is waiting no longer counts as failed.** Since
  omacom/omarchy#19754, a migration exits 75 to stay pending until a package
  lands or a graphical or audio session exists, and `omarchy-migrate` goes on
  with the update. `omarchy-mu-migrate` took that as a failure, so users outside
  `wheel` got "A migration failed for your account" at every login (five of
  the migrations Omarchy added on 2026-11-25 do it). It now keeps the migration
  pending, holds back the ones after it as upstream does, logs it as deferred,
  and exits 4; `omarchy-mu-update` says it will run again later.
- **Factory reset is for administrators.** Setup > Reset Computer (Omarchy
  4.5) wipes every account's home, and any user could start it from the menu.
- **Ready for Omarchy 4.6.** `upstream/` now holds the 4.6.0rc1 files, and
  the forks carry what changed since 4.5.0:
  - Update > Password, one entry in 4.6 that re-keys the system disk and then
    the login (`omarchy-drive-password --login`), changes this person's login
    and their own key slot with `omarchy-mu-user-password`. In 4.5 it stays a
    submenu: `omarchy-mu-menu-sync` no longer lets an action override turn an
    Omarchy submenu into an action.
  - New machine-wide entries are for administrators: Remove > Factory Reset,
    Remove > CLI, Remove > Gaming > Moonlight, Setup > Network > Hostname and
    System > Snapshots; Remove > Dictation also counts Hex.
  - The admin-gate test checks the block against `upstream/` when no Omarchy
    is installed (so CI runs it too), and accepts a gate for an entry only the
    newer snapshot has.
  - The lock screen blanks again after a bound key such as volume lit it
    while locked (Omarchy's lock-screen idle monitor).
  - The fingerprint setup's new full-screen panel, which Omarchy's own menu
    and first-run invitation open, runs its enrollment as root through
    pkexec; the per-user setup stays on `omarchy-mu-setup-security-fingerprint`
    (or fingerprint-omarchy's overlay), which the menu already points at.
- **The Dell XPS 16 N1x speaker tuning reaches every account.** Migration
  1795613633 installs a package and then writes the tuning to the user's own
  `~/.config/pipewire`; read as machine-wide, it was only marked done for
  everyone but the administrator. It is now `mixed`.

## 0.14.2 (2026-11-24)

- **A wrong password on the lock screen counts once.** PAM can answer one
  attempt with both an error and a completion, and each was taken as a failure:
  the counter went up by two, and on a child account the error reported a
  failure while the administrator check the completion had started still ran.
  The first answer settles the attempt and the other is ignored, as are answers
  to an attempt the lock already dropped; a dismissed lock also lets go of the
  typed password (Omarchy 2f5ef897e, not released yet).
- **The lock screen no longer goes dark as soon as it appears.** After a wake of
  a panel the lock had turned off, the five seconds before it blanks again ran
  while the monitor was still lighting up (about five seconds on DisplayPort),
  so the picture vanished as it appeared (omacom/omarchy#19946, open upstream).
  A panel lighting up now gets the 15 seconds a resume already had: after such
  a wake, on a display that just arrived, and for the lock that comes up in the
  first 30 seconds of the session.

## 0.14.1 (2026-11-23)

- **The lock screen lights the panel again after a resume.** A lock that blanked
  the panel before a suspend stayed dark after it: the resume re-armed the blank
  countdown but never woke the display, and opening the lid is no input that
  lights it (Omarchy eb7cfd015, not released yet). Here the wake runs only while
  the session is the one on screen, so a resume never lights the panel from
  behind another user's session.
- **Fingerprint unlock is never left half-configured.** `omarchy-mu-apply-lock`
  installed fprintd's resume hook and stop-timeout drop-in before writing the
  fingerprint PAM service, so a failed write left the two behind without it
  (omacom/omarchy#19845, which upstream's `omarchy-apply-lock` still has). The
  PAM service is written first now, and a hook or drop-in that can't be installed
  takes it back out.

## 0.14.0 (2026-11-23)

- **Setting up the fingerprint reader no longer replaces a custom libfprint.** With
  `fprintd` or `usbutils` missing, `omarchy-mu-setup-security-fingerprint` asked
  pacman for `libfprint-git` too, and `--needed` doesn't keep a newer local build
  of the same name: omarchy-setup's goodix538d fork was downgraded to the repo's
  build and the Goodix 538d reader disappeared from fprintd. Only the missing
  packages are installed now, and `libfprint-git` only when no libfprint is.
- The boot image that records whose password unlocked the disk is rebuilt with
  Omarchy's `omarchy-boot-rebuild` when it is there, which covers systemd-boot as
  well as Limine (Omarchy's move to systemd-boot, omacom/omarchy#19667), then with
  `limine-mkinitcpio`, then plain `mkinitcpio -P`. The message after a failed
  rebuild names the command that was tried.

## 0.13.0 (2026-11-22)

Based on Omarchy 4.5.0 (`upstream/` was 4.5.0rc1, the lock screen rc3).

- The lock screen keeps Omarchy 4.5.0's two resume fixes: after a resume it waits
  15 seconds, not 5, before blanking, so the lock no longer goes dark just as the
  panel lights; and the password field takes the focus back after a VT switch
  (NVIDIA forces one around every suspend), so typing no longer goes nowhere.
- Enrolling a fingerprint walks through it as Omarchy 4.5.0 does: instructions for a
  press or a swipe sensor, each step and retry spelled out, and Touch ID's duplicate
  check not counted as a step. An administrator's setup turns on a reader its
  platform keeps off (Omarchy's `enable-fingerprint` hook); `--all` turns it off
  again.
- Removing your fingerprints with no reader available (off, unplugged) says so
  instead of failing.
- The pending-migrations reminder, and the failed-migration one, are transient: one
  per login, not a copy of each earlier login's next to it.
- The fingerprint invitation at login is in Omarchy's language.
- Update › Kernel, new in Omarchy 4.5.0, is for administrators: it sets the kernel
  the machine boots.
- **Timezone stays an administrator's setting on newer Omarchy.** Omarchy moved
  it from Update to Setup › Region (`setup.region.timezone`), where it was open to
  everyone, and the old `update.timezone` override showed for administrators as a
  bare `update.timezone` row. The block now gates both ids, and
  `omarchy-mu-menu-sync` leaves out an override of an entry the installed Omarchy
  doesn't have, so one block fits 4.5.0 and later releases.

## 0.12.1 (2026-11-10)

- **Switching users no longer asks the person the disk prompt logged in to log out
  first.** SDDM's own automatic login put that desktop on the first console, where
  SDDM 0.21 then fails to show any later login screen. `omarchy-mu-login-select` now
  leaves a one-time pass instead (`/run/omarchy-multiuser/login-once`: the user, this
  boot, the time) and makes them SDDM's last user; the greeter logs them in as it comes
  up, and `omarchy-mu-login-once`, first in SDDM's PAM stack, lets that one login
  through: an empty password, their name, this boot, the last minute, the pass taken
  by the first try. The desktop gets a console of its own, as at the login screen.
  `omarchy-mu-sddm-guard` keeps its two PAM lines right before
  `omarchy-mu-login-match`. Another SDDM theme makes no try and shows the login screen.

## 0.12.0 (2026-11-10)

Closer to Omarchy PR #16920.

- Adding and removing an account are journaled by `omarchy-mu-user-helper`, like a
  password change: `add` makes the account, its key slot and its password as one change,
  which the next run undoes if it stopped before the password and finishes if after;
  `delete` locks the account, then takes its key, map entry, sudo grants and the account,
  and a stop part way is finished by the next run. `forget` is gone.
- Removing an account asks for your password, before anything changes.
- Root's password follows its holder (`/etc/omarchy-multiuser/root`), as in the PR,
  instead of being locked while there are several people: the holder's password
  changes take root along, removing the holder hands root to whoever removes them,
  and taking the holder's administrator rights hands it over first (`root-take`).
  A root an earlier version locked comes back with its owner's next change.
  `omarchy-mu-accounts lock-root` and `root-sync` are gone.
- No record ever takes the disk's last key slot, not even a journal being finished.
- Ready for Omarchy's own Setup › Users: once its `omarchy-user-helper` and
  `omarchy-login-select` are installed, `omarchy-mu-handoff` (pacman hook, and on
  install/upgrade) copies the slot map and root's holder to `/etc/omarchy/users`
  and rebuilds the boot image with Omarchy's wrapper alone. Login-select, the PAM
  line, the helper and the account commands step aside for Omarchy's.
- Menu, as in the PR: *Setup › Users* is there for everyone, with *Change Password*
  (your own; anyone's for an administrator), and *Update › Password › User* is gone.
  *Update › Password › Drive Encryption* (`omarchy-mu-drive-password`) leaves the
  system disk out once each person's password is their own key to it, and says so
  when no other encrypted drive is left. Add Nerd Font icons to user management entries.
- Children, from the PR: `omarchy-mu-user-add --child` makes an account in
  `omarchy-child` (and `omarchy-users`), with no other groups and a local git
  identity. Blocked apps per person (*Setup › Users › Blocked Apps*,
  `omarchy-mu-user-apps`): an ACL denies each program, again after every upgrade
  (pacman hook), and the entry is hidden in the person's own launcher. A new child
  starts with the PR's list. An administrator's password also opens a child's lock
  screen (`omarchy-mu-user-helper adult-check`, rate limited and logged). Screen time,
  the Kids themes and the web allowlist wait on Omarchy.
- The commands root runs without a root password (`omarchy-mu-user-helper`,
  `omarchy-mu-apply-lock`, `omarchy-mu-fido2-authfile`, `omarchy-mu-login-match`)
  start only as `bash -p` by their shebang, start again without `BASH_ENV`,
  `SHELLOPTS`, exported functions and the like, and as root use a fixed `PATH` and
  umask, as in the PR (`lib/omarchy-multiuser/security.sh`). The `OMU_*` overrides
  are also ignored under PAM, and by the helper whenever it is root.
  `omarchy-mu-apply-lock` through sudo no longer takes `OMARCHY_PATH` from its caller.

## 0.11.1 (2026-11-07)

- Menu: entries the block changes in Omarchy's menu (*Install*, *Update ›
  Omarchy*, *Update › Channel*, the security and removal entries…) showed their
  bare id, with no icon. Omarchy gives a user entry without a label its id
  before merging it over its own, so `omarchy-mu-menu-sync` now writes them
  whole: Omarchy's entry, labelled in the menu's language with the English
  label kept for the search, then the block's fields. An id the file already
  sets outside the block, such as omarchy-setup's overrides of the FIDO2 and
  fingerprint entries, is left to that entry instead of being replaced.

## 0.11.0 (2026-11-05)

- Menu: **System › Switch User** and *Setup › Users*' entries are written in the
  language Omarchy shows, in all of its languages, with the English label kept for
  the search. The menu translates only its own rows, so `omarchy-mu-menu-sync` does
  it, at each login and when the language changes (`omarchy-mu-menu-sync.path`,
  enabled along with `omarchy-mu-login.service`, and on upgrade where that is).

## 0.10.1 (2026-11-05)

- The only account on an encrypted disk is no longer logged in automatically when the
  disk has a token (TPM2, FIDO2, clevis): it may have opened with nobody typing a
  password, which started the machine into an open desktop. The login screen shows.

## 0.10.0 (2026-11-05)

**The password says who you are**, as in Omarchy PR #16920. This replaces the list of
users on the login screen. See "Coming from an earlier version" in the README.

- Each account's password is also its own LUKS key slot, on encrypted installs, in
  `/etc/omarchy-multiuser/slots`. It has at least 6 characters and is nobody else's.
- The disk prompt picks the person: the boot image notes which slot opened the disk
  (`omarchy-mu-luks-slot`), and `omarchy-mu-login-select` opens that person's desktop,
  once. With one account on an encrypted disk, it is logged in.
- The login screen is a password box that finds the account (`omarchy-mu-login-match`).
  The user list, **Other user…** and choosing a password at the first login are gone.
- `omarchy-mu-user-password` changes a password everywhere at once, also from
  *Update › Password › User*. `omarchy-mu-user-helper` does it as root, journaled.
- `omarchy-mu-user-add` asks for the new password and yours; `--luks` and
  `--set-password` are gone. `omarchy-mu-user-remove` takes the key off the disk without
  anyone's disk password. `omarchy-mu-luks-enroll` and `omarchy-mu-accounts first-login`
  are gone.
- Logging out a desktop opened by the disk prompt, when removing an account or taking
  its rights, brings the login screen back: SDDM shows nothing there after a forced end.
- Greeter: typing and the F keys work again after going to another console and back.
- Removing the package turns off its path units first, which kept the PAM line in place,
  and leaves no dangling link to the migration watchers.
- Depends on `perl`, no longer on `gettext`.

Also from Omarchy PRs #16100 and #16920, and the session-switching findings posted there.

- Lock screen: **Switch user** isn't offered while a desktop holds the first
  console, as an automatic login's does until its first logout. SDDM's greeter
  fails there and leaves the screen dark.
- Lock screen: a login screen already running is gone back to instead of asking
  for a second one, which fails on the same console; F5 can't ask twice in a row.
- Lock screen: a password or fingerprint accepted once the session is in the
  background doesn't open it, and neither a resume nor a screen coming back gives
  a session in the background the fingerprint reader.
- Menu: **System › Switch User** (`omarchy-mu-user-switch`) locks this desktop, then
  opens the person's running session or the login screen.
- Menu: *Setup › Users*' entries no longer turn up in the search of users outside
  wheel.
- `omarchy-mu-user-add` refuses while `/etc/sddm.conf` logs someone in automatically.
- `omarchy-mu-user-remove` stops when the account's key can't be taken off the disk,
  instead of saying it removed the account while that password still opens the disk.
- SDDM: `ReuseSession=true` is set here, since coming back to a session relies on it.

## 0.9.0 (2026-11-03)

The lock screen can switch user and turn the machine off without unlocking.

- Lock screen: **Switch user** (F5), **Suspend** (F1), **Reboot** (F3) and
  **Shut down** (F4), by click or key, each only when the machine can do it.
  Rebooting and shutting down ask for a confirmation first. It is a fork of
  `omarchy.lock`, which `omarchy-mu-login` enables once per account as
  `lbssousa.lock`; `omarchy plugin disable lbssousa.lock` goes back, and removing
  the package restores `omarchy.lock` for every account.
- Coming back through the login screen after **Switch user** asks for the
  password once. Any other lock still ignores logind's unlock.
- A session locked in the background no longer dims the displays or holds the
  fingerprint reader. A key or click that wakes a dark screen only wakes it.
- Greeter: the logo and password box stay in place when an account that chooses
  its password is selected, with the notice now under the boxes.
- Greeter: the user list slides, keeps a row visible on each side of the
  selection, and the mouse wheel changes the user.

## 0.8.1 (2026-11-03)

The login screen can turn the machine off.

- Greeter: suspend, hibernate, reboot and shut down at the bottom of the screen,
  by click or with F1 to F4, each only when SDDM says the machine can do it.
  Rebooting and shutting down ask for a confirmation first.

## 0.8.0 (2026-11-03)

New accounts choose their own password, from the greeter.

- New accounts choose their password at the login screen: `omarchy-mu-user-add`
  leaves them locked until everything else is done, then runs the new
  `omarchy-mu-accounts first-login <user>`. `--set-password` asks for it up
  front, as before, which is also the fallback when the greeter can't do it.
- `first-login` only opens a locked account, sets the empty password and its
  expiry in one write (`passwd -d -e`) and checks the result, and refuses
  machines whose PAM prompts are in English, which SDDM answers wrongly.
- Greeter: Enter in the **Other user…** field moves on to the password box
  again; it had stopped when the boxes became their own component.
- Depends on `gettext`.

## 0.7.0 (2026-11-02)

More from Omarchy PR #16100, and what reading it showed was missing here.

- Migrations: every administrator's are recorded, not only those of whoever
  was enabled by hand: `omarchy-mu-migrate-record@<admin>.path` follows wheel
  (`omarchy-mu-accounts sync-migration-watchers`, run when adding, promoting,
  demoting and removing, and on upgrading to this version). Markers an account
  had before becoming an administrator don't count, as its first setup marks
  every migration done without running any; the machine's first administrator
  is the exception.
- `omarchy-mu-user-remove` refuses system accounts, asks whether to delete the
  home instead of always deleting it (without an option, **keeping** is now the
  default answer; `--delete-home` is new), won't delete a home holding an
  unfinished disk password change's note, and logs out an account with programs
  running, lingering included, before anything changes. When `userdel` removes
  the account but not its home, the rest still finishes.
- `omarchy-mu-user-add` refuses a name whose group or `/home` folder exists.
- `omarchy-mu-user-admin off` fails instead of saying the rights are gone when
  `sudo -l -U` still shows a rule for every command, whatever it names, or the
  account is in `docker`, also as its primary group. Logging out also ends
  programs outside a session.
- The last administrator is the last one who can log in, and an administrator
  through the primary group counts.
- Administrator checks without a user go by the session's groups, like sudo.
- Administrators' migrations notice: waits out a running update, counts again,
  and a click runs `omarchy-mu-migrate`, under the machine-wide lock.
- `omarchy-mu-update-log.path` moves a finished update's log aside, also for an
  update started from the bar, which used to block the next administrator.

## 0.6.0 (2026-10-27)

- Menu: Setup > Security > Fido2 opens the
  [security-key-omarchy](https://github.com/lbssousa/security-key-omarchy)
  overlay whenever the shell has the `lbssousa.security-key` plugin, and the
  terminal registration otherwise.
- `omarchy-mu-fido2-authfile` also runs through `pkexec` (the caller from
  `PKEXEC_UID`), with its own polkit action,
  `org.omarchy-multiuser.fido2-authfile`, that asks for the user's own
  password and is refused outside `wheel` and `omarchy-users`. That is how
  the overlay, which has no terminal for sudo, saves keys in the shared
  `/etc/fido2/fido2`. `remove-key` takes out one key, by the handle on
  stdin, instead of the user's whole line.
- Menu: the administrators-only gate follows Omarchy 4.5.0rc2's move of
  Style > Unlock to Appearance > Unlock (`appearance.unlock`).

## 0.5.0 (2026-10-27)

From Omarchy PR #16100.

- Polkit: users outside wheel are refused `pkexec
  omarchy-theme-set-browser-policy` outright, instead of being asked for an
  administrator's password at the first login and at every theme change.
  The browsers keep the color an administrator's theme set.
- Bar: the update icon, which only led users outside wheel to sudo's
  refusal, comes off their bar once (`omarchy-mu-update-widget-sync`, at
  login), and goes back where it was if they become administrators.
- `omarchy-mu-user-admin <user> on|off` (*Setup › Users › Administrator
  Rights*) gives or takes away administrator rights. Taking them deletes
  the account's sudo grants before it leaves wheel, keeps it in
  `omarchy-users`, and offers to log it out, since open programs keep sudo.

## 0.4.0 (2026-10-27)

- Menu: Setup > Security > Fingerprint opens the
  [fingerprint-omarchy](https://github.com/lbssousa/fingerprint-omarchy)
  overlay whenever the shell has the `lbssousa.fingerprint` plugin, from its
  package or from `omarchy plugin add`, and the terminal enrollment
  otherwise.

## 0.3.0 (2026-10-27)

More from Omarchy PR #16100.

- Mixed migrations: a privileged step about the user's own account (their
  name, `user:group` or a path in their home) fails instead of being
  skipped, and the migration waits for an administrator.
- Menu: for users outside wheel, the Remove entries that drop packages and
  the machine-wide Update entries (channel, firmware, time zone, time,
  Plymouth, trackpad) are hidden.
- Greeter: accounts with an empty, expired password (`passwd -d`,
  `chage -d 0`) choose their password at the login screen, typed twice.
  `omarchy-mu-sddm-sync` lists them in `theme.conf.user` and its path unit
  also watches `/etc/shadow`.

## 0.2.0 (2026-10-24)

Ideas taken from Omarchy PR #16100 (administrator and limited accounts).

- Root's password locked while there are several accounts, back to the only
  administrator's when one is left (`omarchy-mu-accounts root-sync`).
- Account removal deletes the installer's and `omarchy-sudo-passwordless`'
  sudo grants; new accounts never reuse a UID that owns a kept home; adding an
  administrator writes the `%wheel` sudo rule when it is missing.
- Machine-wide locks for account changes and for administrators' updates and
  migrations; another administrator's `/tmp/omarchy-update.log` is moved
  aside instead of blocking the update.
- Mixed migrations' `sudo` stub drains stdin, so `… | sudo tee` no longer
  breaks the pipe.

## 0.1.0 (2026-10-22)

First version, based on Omarchy 4.5.0rc1.

- SDDM greeter `omarchy-multiuser`: users listed by full name, an optional
  "Other user…" field, Omarchy's look, colors following Style › Unlock.
- No autologin: `zz-omarchy-multiuser.conf` plus `omarchy-mu-sddm-guard`.
- Per-user FIDO2 lines in the shared authfile; per-user fingerprints, with
  the lock screen's fingerprint PAM kept while any user has prints.
- Migrations for users outside wheel, gated on an administrator's run.
- `omarchy-mu-user-add`/`-remove`, `omarchy-mu-luks-enroll`.
- Menu entries pointing at the forks, kept at every login.
