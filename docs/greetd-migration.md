# Moving from SDDM to greetd

Omarchy replaces SDDM with greetd and a Quickshell login screen in
omacom/omarchy#20404 (merged into `quattro` on 2026-11-28, after 4.6.0rc1).
Its migration (`upstream-next/migrations/1795834060.sh`) runs
`omarchy-system-login --from-sddm`, enables `greetd.service`, disables
`sddm.service` and asks for a reboot. From that boot on, nothing of this
package that hangs off SDDM runs, and the login screen is Omarchy's
single-user one. This is the plan for the port; the snapshot it refers to is in
`upstream-next/`.

## What breaks

| Today (SDDM) | After Omarchy's migration |
|---|---|
| `sddm.service.d/omarchy-mu-login-select.conf` picks, at every greeter start, the one automatic login for whoever opened the disk | The drop-in never runs; greetd's `initial_session` signs in whoever SDDM's `autologin.conf` or `state.conf` named, if `--from-sddm` found one. On a machine with several accounts that is the wrong person, or nobody |
| Theme `omarchy-multiuser`: one password box that finds the account (`omarchy-mu-login-match`), Suspend/Hibernate/Reboot/Shut down | `default/splash/ui/greeter.qml`: a password for **one** user (`greeter <user>` in `config.toml`), no power actions. Other accounts can't log in except on a text console |
| `omarchy-mu-login-match` and `-login-once` first in `/etc/pam.d/sddm` (`omarchy-mu-sddm-guard`) | Sessions authenticate under `/etc/pam.d/omarchy-login` → `greetd` → `system-local-login`; neither line is there |
| One-time pass + SDDM `[Last] User=` (`state.conf`) | No state file; the greeter is given its user on the command line |
| Switch user: `SwitchToGreeter` on `org.freedesktop.DisplayManager.Seat`, a new greeter on a free VT, locked session behind it | greetd runs **one session at a time** (greeter → session → waits for it to end → greeter). No D-Bus API, and its IPC (`greetd-ipc(7)`) only creates new sessions: no second greeter while a desktop runs, no switching to or unlocking an existing one |
| Login back into a locked session: SDDM asks logind to unlock it, and the lock (`shell/lock/Service.qml`, `awaitingGreeterUnlock`) listens | Nobody asks logind to unlock |
| `omarchy-mu-sddm-sync` copies colors `omarchy-plymouth-set` wrote into the stock SDDM theme | Colors come from `/var/lib/omarchy/login/colors` (`omarchy-theme-set-login-colors`), written on every theme change |
| `omarchy-mu-sddm-guard` removes Omarchy's autologin from `/etc/sddm.conf.d` | Omarchy's autologin lives in `/etc/greetd/config.toml` (`[initial_session]`), rewritten whole by `omarchy-system-login` (setup, first-boot cleanup unit, migration) |

What stays as it is: the LUKS slot map and the initramfs wrapper (the splash
talks to `encrypt` through its own `plymouth` shim, so check the wrapper still
runs after `encrypt` with `omarchy-splash` in place of `plymouth`), FIDO2,
fingerprints, migrations, the update lock, the menu and the lock screen's own
unlock.

## Design

### Our own greetd configuration

Omarchy owns `/etc/greetd/config.toml` and rewrites it whole. Rather than
fight that with a guard, run greetd on a file of ours:

- `usr/lib/systemd/system/greetd.service.d/omarchy-multiuser.conf`:
  `ExecStart=` / `ExecStart=/usr/bin/greetd --config /run/omarchy-multiuser/greetd.toml`,
  plus `ExecStartPre=/usr/bin/omarchy-mu-login-select` (it writes that file).
- `omarchy-mu-login-select` writes `[terminal] vt = 1, text_mode = false`,
  `[general] service = "omarchy-login"`, `[default_session]` running our
  greeter as `greeter`, and `[initial_session]` with `login-session` for the
  slot owner **only** when it chose one this boot. greetd itself runs
  `initial_session` once a boot (its runfile), which is what the one-time pass
  emulated under SDDM; `omarchy-mu-login-once` may go.
- Omarchy's `omarchy-system-login` keeps writing its file, unread. The guard's
  autologin job reduces to refusing an `/etc/greetd/config.toml` that a user
  points greetd at by hand (open question: is that worth checking at all?).
- The wait-drm drop-in (`10-omarchy-wait-drm.conf`) keeps working: drop-ins
  merge, and ours sorts after it.

Open: is `initial_session` on VT 1 a problem for Switch user, as SDDM's
autologin on the first console was? See the next section.

### Switch user: one greetd per VT

Since greetd holds one session per instance, the first instance (VT 1) is busy
for as long as the first desktop runs. Switch user starts **another instance**
on a free VT: `greetd --vt N --config …` exists for exactly this
(`greetd(1)`: "useful when starting an instance per VT").

- `omarchy-mu-greeter@.service` (template, `%i` = VT): `greetd --vt %i
  --config /run/omarchy-multiuser/greetd-switch.toml` (no `initial_session`),
  `Conflicts=getty@tty%i.service`, `StopWhenUnneeded`/exit after the session
  it started ends.
- `omarchy-mu-lock-action switchUser` and `omarchy-mu-user-switch`: find a
  free VT (`fgconsole --next-available`), start the instance (polkit or a
  narrow sudoers rule for `omarchy-users`), `chvt` to it. Replaces
  `SwitchToGreeter`, which only SDDM implements.
- Reusing an idle greeter (`greeter_session` in `omarchy-mu-lock-action`)
  stays: a greeter session of class `greeter` on seat0 is activated instead of
  starting a new instance.
- `omarchy-system-login-recover` restarts only `display-manager.service`;
  check what a template instance stranded by sleep needs.

To verify on hardware: VT allocation and logind seat activation with two
greetd instances, and what greetd does with `switch = true` while another VT
holds a Hyprland.

### The greeter

Fork `default/splash/ui/greeter.qml` (+ `Splash.qml`, `Password.qml`) into
`greeter/` and ship our own `greeter` script and `greeter.lua` beside it,
pointing Quickshell at our QML. Ported from `sddm/omarchy-multiuser`:

- **Password search** (`Password.js`): `Greetd.createSession(user)` for the
  last user first, `respond(password)`; on `authFailure`, `cancelSession()` and
  the next account (`omu_human_users`). `omarchy-mu-login-match` in
  `/etc/pam.d/omarchy-login` keeps a wrong account cheap. The last user needs a
  home of our own (`/var/lib/omarchy-multiuser/last-user`, written by
  `omarchy-mu-login` at session start) now that SDDM's `state.conf` is gone.
- **Power actions** (`Power.js`): no `sddm.canSuspend()`; ask logind
  (`busctl call … CanSuspend`/`CanHibernate`/`CanReboot`/`CanPowerOff`) and
  act through it as the `greeter` user (polkit allows the active seat session
  by default).
- **Colors**: `SplashColors` from `/var/lib/omarchy/login/colors`, as
  Omarchy's; `omarchy-mu-sddm-sync` and its path unit go.
- **Back into a locked session**: when the password matches a user who already
  has a session on seat0, don't start a second desktop. The greeter can't
  unlock someone else's session (polkit `lock-sessions` is administrators'),
  so either a root helper behind a narrow polkit action ("unlock and activate
  the session of the user greetd just authenticated"), or the greeter only
  activates the session and the lock asks for the password again. Decide
  before porting `awaitingGreeterUnlock`.
- **Strings** (`Strings.js`, i18n) carry over.
- **Testing**: `sddm-greeter-qt6 --test-mode` goes; the shell has
  `quickshell` offscreen with a fake `Greetd` (or `omarchy agent look`-style
  screenshots). `just lint` targets the new QML.

### PAM

- `omarchy-mu-sddm-guard` → `omarchy-mu-pam-guard`: keep
  `omarchy-mu-login-match` first in the auth stack of `/etc/pam.d/omarchy-login`
  (shipped by omarchy-settings, so upgrades replace it), same `[success=die
  default=ignore]` line; watched by a path unit and the pacman hook
  (`Target = omarchy-settings`, `greetd`).
- If `[initial_session]` replaces the one-time pass, `omarchy-mu-login-once`
  and its two PAM lines go. `initial_session` doesn't go through `auth` at
  all, so nothing replaces them.
- Watch omacom/omarchy#20539/#20542 (gnome-keyring missing from
  `omarchy-login`): whatever lands changes the file we edit.

### Packaging and transition

- `depends`: drop `sddm`, add `greetd` (and `quickshell`, which Omarchy has).
  For one release, support both: everything SDDM-side checks
  `systemctl is-enabled sddm.service` and steps aside otherwise, and the new
  units check greetd. Then drop SDDM.
- Our migration must land **with or after** Omarchy's: if `omarchy-system-login
  --from-sddm` runs first it carries SDDM's state, which with
  `zz-omarchy-multiuser.conf` holds no autologin, so greetd shows Omarchy's
  single-user screen until ours is installed. Gate the new files on
  `/etc/pam.d/omarchy-login` existing, like `omarchy-system-login` does.
- `post_remove`: drop our greetd drop-in, so greetd goes back to Omarchy's
  `config.toml`; take our lines out of `/etc/pam.d/omarchy-login`.
- `upstream-next/` moves into `upstream/` (`MAP`, `share/upstream.sha256`)
  once a release ships it; `upstream/sddm/` and `sddm/omarchy-multiuser/` go.
- README sections "The greeter", "The lock screen" and "One password, one
  person" name SDDM throughout; rewrite them with the port.

## Order of work

1. Greeter fork with password search, run by our greetd config on VT 1, with
   `login-select` writing `initial_session`. Test in a VM with the `quattro`
   branch of Omarchy (`omarchy dev link` or the edge channel).
2. PAM guard for `omarchy-login`.
3. Switch user with a second greetd instance; then the unlock-on-return path.
4. Power actions, colors, strings, tests.
5. Transition: both display managers for a release, then drop SDDM.

## Watch upstream

- omacom/omarchy#20539 / #20542: gnome-keyring in `omarchy-login`.
- omacom/omarchy#20594: Passwordless Login on unencrypted drives also writes
  greetd autologin.
- omacom/omarchy#20608: splash never stopped with a cgroup v1 hierarchy.
- omacom/omarchy#20593: shutdown handoff to Plymouth (orders on
  `display-manager.service`; a second greetd instance may need the same).
- The next 4.6.0 rc: when it carries #20404, that is the deadline for step 1.
