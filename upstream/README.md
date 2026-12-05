# The Omarchy files the forks are based on

Unmodified copies from **Omarchy 4.6.0rc4** (`VERSION`; package `4.6.0rc4-1`,
which has no tag on GitHub).
`MAP` pairs each snapshot with the installed file it came from and the fork
in this repository. Omarchy is MIT licensed, like this project.

`MAP-sddm` does the same for the two SDDM-era files Omarchy dropped with
greetd (`omarchy-plymouth-set` and the SDDM theme's `Main.qml`). They stay
frozen at 4.6.0rc1, the last Omarchy with SDDM, as the base of
`omarchy-mu-sddm-sync` and the SDDM theme until those are removed;
`diff-base` reads both, `diff-upstream` and the pacman hook only `MAP`.

- `just diff-base` shows exactly what each fork changes. The same diff is in
  every CI run's summary.
- `just diff-upstream` shows what a newer installed Omarchy changed since the
  snapshot; the package's pacman hook (`omarchy-mu-check-upstream`) warns when
  that happens.
- To move to a newer Omarchy: merge its changes into the forks, with the old
  copies as the base (`git merge-file <fork> upstream/<file> <installed>`),
  then `just refresh-upstream`.

`omarchy-provision-owner`, `omarchy-plymouth-set` and `omarchy-menu.jsonc`
are references rather than bases: `omarchy-mu-user-add` follows
provision-owner's `finalize_user`, `omarchy-mu-sddm-sync` reads what
plymouth-set writes, and `share/menu-block.jsonc` overrides menu ids.

Nothing here is installed.
