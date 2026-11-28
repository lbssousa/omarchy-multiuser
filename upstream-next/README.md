# The Omarchy files the greetd port will be based on

Unmodified copies from Omarchy's `quattro` branch at **d0190471**
(`d0190471dc347c3ff84a16155d310e857f82296a`, omacom/omarchy#20404, "Replace
Plymouth with the Omarchy boot splash, and SDDM with greetd's login screen"),
merged 2026-11-28 and in no release yet (4.6.0rc1 still ships SDDM).

They are here to read and diff against while the port is prepared
(`docs/greetd-migration.md`). Nothing here is installed, and nothing is in
`upstream/MAP` or `share/upstream.sha256` yet: once an Omarchy release ships
them, they move into `upstream/` with `just refresh-upstream`, and this
directory goes.

| Snapshot | Why it matters here |
|---|---|
| `bin/omarchy-system-login` | Writes all of `/etc/greetd/config.toml` (greeter user, `initial_session` autologin); `--from-sddm` is what the migration runs |
| `bin/omarchy-system-login-recover` | Restarts `display-manager.service` after sleep when no seat session exists |
| `bin/omarchy-system-wait-drm` | `ExecStartPre` of greetd (replaces the SDDM drop-in) |
| `bin/omarchy-provision-owner` | Calls `omarchy-system-login <user> --autologin` and a one-shot `--no-autologin` cleanup unit; reference for `omarchy-mu-user-add` |
| `bin/omarchy-upgrade-to-quattro` | Older path that wrote SDDM autologin |
| `bin/omarchy-theme-set-login{,-colors}` | Login colors now in `/var/lib/omarchy/login/colors`, replacing what `omarchy-mu-sddm-sync` reads from `omarchy-plymouth-set` |
| `default/splash/greeter`, `greeter.lua` | Hyprland + Quickshell greeter run by greetd as `greeter`, for one user (`$1`) |
| `default/splash/ui/greeter.qml`, `Splash.qml`, `Password.qml` | The login screen: base for the multi-user greeter fork |
| `default/splash/login-session`, `login-session.env` | The session greetd starts (uwsm Hyprland) and its PAM env |
| `default/splash/layouts` | Keyboard layouts the greeter types with |
| `etc/pam.d/omarchy-login`, `greetd-greeter` | New PAM stacks: where `omarchy-mu-login-match` / `-login-once` go instead of `/etc/pam.d/sddm` |
| `etc/systemd/system/greetd.service.d/10-omarchy-wait-drm.conf` | Omarchy's greetd drop-in |
| `migrations/1795834060.sh` | The SDDM → greetd migration every machine runs |
| `docs/boot-splash.md` | Omarchy's own description of the splash, the greeter and their limits |
