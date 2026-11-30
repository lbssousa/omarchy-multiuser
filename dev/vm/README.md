# Trying omarchy-multiuser in a VM

The tests in `tests/` run against fake trees and stubs. What they can't reach is
the real thing: the LUKS prompt (Plymouth on 4.6, the Omarchy splash after it),
SDDM and greetd, Hyprland, logind switching consoles. This is a VM for that, and
a checklist of what to look at.

It installs **Omarchy 4.6 (SDDM)** from its ISO, then moves the same machine to
the **`edge` channel**, whose `omarchy-dev` is built from Omarchy's `quattro`
branch (greetd). That is how people's machines will get greetd: through
Omarchy's own migration. One install covers both login screens and the switch
between them. (Not the `dev` channel: that one links Omarchy to a source
checkout in `~/omarchy`.)

## Once: the host and the base disk

```bash
dev/vm/vm deps            # what the host is missing; then the pacman line it prints
dev/vm/vm fetch           # the 7 GB ISO and its signature, checked against Omarchy's key
dev/vm/vm install         # boots the ISO with an empty 40 GB disk
```

In the installer: any keyboard, user **`owner`**, a password of 6 characters or
more (it is also the disk's), the virtio disk (`/dev/vda`). Every install is
encrypted. When it reboots into Omarchy, log in once, then shut the VM down
(`Super + Esc` > Shutdown). That disk is the base; it is never booted again
while copies of it exist.

Tip: in the VM, _Appearance > Animations_ is off already (a VM renders on the CPU).

## Every try: a throwaway copy

```bash
just package                       # on the host: packaging/omarchy-multiuser-*.pkg.tar.zst
dev/vm/vm fresh try1               # a copy of the base
dev/vm/vm run try1
dev/vm/vm key try1 ctrl-alt-f2     # keys QEMU's window would keep for itself
```

In the guest, the host's `packaging/` is the 9p tag `host`:

```bash
sudo mount -t 9p -o trans=virtio,ro host /mnt
sudo pacman -U "$(ls -t /mnt/omarchy-multiuser-*.pkg.tar.zst | head -1)"   # the newest build
sudo systemctl enable --now omarchy-mu-sddm-guard.path omarchy-mu-sddm-sync.path omarchy-mu-apply-lock.path
sudo systemctl --global enable omarchy-mu-login.service
omarchy-mu-user-password owner     # your password becomes your own key slot
omarchy-mu-user-add                # bob, a limited account, with a password of his own
```

Reboot after adding bob: the boot image is rebuilt with the slot wrapper.

## A. Omarchy 4.6, SDDM (nothing should have changed)

| # | Do | Expect |
|---|---|---|
| A1 | Boot, type **bob's** password at the disk prompt | bob's desktop, no login screen |
| A2 | Reboot, type **owner's** | owner's desktop |
| A3 | Log out; at the login screen type bob's password | bob's desktop (password search) |
| A4 | Lock (`Super + Ctrl + L`), F5 | the login screen, the session locked behind it |
| A5 | Log bob in from there, then lock and F5 again, owner's password | back to owner's desktop, no second password |

## B. Moving to greetd

```bash
omarchy-channel-set edge   # omarchy-dev and omarchy-settings-dev, then omarchy-update
```

`omarchy-dev` provides `omarchy`, so omarchy-multiuser stays installed through the
swap. Omarchy's migration switches SDDM to greetd and Plymouth to the splash.
Before rebooting, check:

```bash
pacman -Q omarchy-dev omarchy-settings-dev omarchy-multiuser
systemctl is-enabled greetd sddm                    # enabled, disabled
readlink /etc/systemd/system/display-manager.service
systemctl cat greetd | grep -A4 omarchy-mu          # our drop-in, after Omarchy's
grep -h '^HOOKS\|omarchy-mu' /etc/mkinitcpio.conf.d/*.conf | head   # omarchy-splash, encrypt, ours after it
```

## C. greetd

| # | Do | Expect | Look at |
|---|---|---|---|
| C1 | Boot, type **bob's** password at the splash | bob's desktop straight from the splash, no login screen | `cat /run/omarchy-multiuser/luks-slot.used`; `sudo cat /run/omarchy-multiuser/greetd.toml` has `[initial_session]` with bob |
| C2 | Reboot, **owner's** | owner's desktop | same |
| C3 | Log out | **our** login screen (Omarchy's look, the power keys along the bottom), naming nobody | `journalctl -b -t omarchy-greeter` |
| C4 | Type bob's password (owner logged in last) | bob's desktop; `faillock --user owner` shows **no** failure | `journalctl -b -u greetd` |
| C5 | A password that is nobody's | the field turns red; one failure per account in `faillock` | |
| C6 | Empty Enter | nothing at all | |
| C7 | F3, then Esc; F3, type a letter; F3, wait 10 s | the question under the field each time, then gone | |
| C8 | F4, Enter | the VM shuts down (with someone else's session open too) | |
| C9 | F1 | suspends (wake with a key in QEMU's window) | |
| C10 | Shift+Tab, the eye, Tab | as on Omarchy's own login screen | |

## D. Switch user under greetd

Log owner in, then:

| # | Do | Expect | Look at |
|---|---|---|---|
| D1 | Lock, Switch user (F5) | a login screen on **tty2**, owner's desktop locked behind it | `systemctl status omarchy-mu-greetd@2`; `cat /run/omarchy-multiuser/greetd-tty2.toml` |
| D2 | Esc there | back to owner's locked desktop; the unit is inactive, not failed | `journalctl -b -u omarchy-mu-greetd@2` |
| D3 | D1 again, wait a minute | the same, on its own | |
| D4 | D1, bob's password | bob's desktop on tty2; owner's still there | `loginctl list-sessions` |
| D5 | In bob's: lock, F5, owner's password | owner's desktop, whose lock asks owner's password again (expected) | |
| D6 | _System > Switch User_ from owner's, pick bob | bob's desktop, locked: his password | |
| D7 | bob logs out | the login screen on tty2; a minute later, owner's desktop | |
| D8 | With sessions on ttys 1 to 6 (log some in from tty2..), Switch user | "No console left" in the menu; not offered on the lock screen | |
| D9 | At the first console's login screen, owner's password while owner's desktop runs on tty3 | owner's desktop on tty3 (gone back to), not a second one | `loginctl list-sessions` |

## E. Odds and ends

| # | Check | Expect |
|---|---|---|
| E1 | As bob: _Setup > Security_ | no Passwordless Login (administrators only) |
| E2 | As owner: Passwordless Login, Next boot; reboot | the splash doesn't ask; **the login screen**, not owner's desktop |
| E3 | `sudo omarchy-mu-sddm-guard --check` | exits 0, nothing to say |
| E4 | `pacman -Qi omarchy-multiuser \| grep -i depends` | no sddm |
| E5 | `sudo pacman -R omarchy-multiuser`, reboot | Omarchy's own login screen (for one person) again |

When something fails, these say the most: `journalctl -b -u greetd -t omarchy-greeter
-t omarchy-session`, `journalctl -b -u 'omarchy-mu-greetd@*'`, the greeter's own log in
`/run/user/$(id -u greeter)/quickshell/`, and `loginctl list-sessions`.
