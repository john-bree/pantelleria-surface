# State inventory

Per-host inventory of canonical mutable state on pantelleria hosts: what
lives where, who creates it, and what backs it up. Maintained per the
`state-inventory` skill (`.agents/skills/state-inventory/`). Sources of
truth: `modules/features/restic.nix` `hostConfig` (the backup-worthy set),
`systemd.tmpfiles.rules` / `StateDirectory` (the creators), and
`rg -n IMPERATIVE modules/` (one-time manual seeds).

Classes: **canonical** = mutable, not cheaply rebuildable (back it up);
**derived** = rebuildable from other sources (rebuild recipe, no backup);
declarative config is owned by its module and gets no row.

## jehoel

| Path | Owner:group mode | Creator | Class | Backup | Notes |
|---|---|---|---|---|---|
| `/etc/ssh`, `/etc/machine-id`, `/etc/NetworkManager` | root:root | NixOS activation + sshd first boot | canonical | restic jehoel | SSH host keys = sops age identity — never regenerate; not all of /etc (passwd hashes stay out of backups) |
| `/home/john/data` | john:users 0755 | dev-dirs.nix tmpfiles | canonical | restic jehoel | phoenix SQLite (stop/start around snapshot), himalaya downloads |
| `/home/john/vault` | john:users 0755 | dev-dirs.nix tmpfiles | canonical | restic jehoel | `vault/sb` is a standalone git repo, single-writer jehoel |
| `/home/john/src` | john:users 0755 | dev-dirs.nix tmpfiles | canonical | restic jehoel | `target/`, `node_modules/` excluded; push early — unpushed work lives only here |
| `/home/john/.ssh` | john:users 0700 | john.nix activation (host-key copy) | canonical | restic jehoel | personal key = copy of host key |
| `/home/john/.local/share/atuin` | john:users | atuin first use | canonical | restic jehoel | shell history DB |
| `/home/john/.local/state/aven` | john:users | aven first use | canonical | restic jehoel | db.sqlite + WAL + sync-server storage |
| `/home/john/.pi` | john:users | pi first use + activation symlinks | canonical | restic jehoel | session transcripts = funes episodic source |
| `/home/john/.opencodereview/sessions` | john:users | ocr.nix activation (install -d) + runtime | canonical | restic jehoel | config re-deploys at activation; raw/ aged out 30d |
| `/home/john/.radicle` | john:users 0700 | IMPERATIVE `rad auth` bootstrap (radicle.nix) | canonical | restic jehoel | DID key, node db, tracked repos |
| `/var/lib/hermes` | service user 0755 | hermes.nix tmpfiles (+ 00-hermes-agent-home.conf counter-rule) | canonical | restic jehoel | tools/, cache/, logs/, installs/ excluded |
| `/var/lib/funes` | john:users 0755 | funes.nix tmpfiles | canonical | restic jehoel | Lance memory + spool; rebuildable from transcripts, but transcripts can be lost |
| `/var/lib/gno` | john:users 0755 | gno.nix tmpfiles | canonical | restic jehoel | facts = markdown; data/ (index) + cache/ (models) derived, excluded |
| `/var/lib/jellyfin` | john:users 0700 | upstream tmpfiles (jellyfinDirs) | canonical | restic jehoel | library/, transcodes/ excluded |
| `/var/lib/transmission` | john:users 0750 | upstream StateDirectory | canonical | restic jehoel | Downloads/, .incomplete/ excluded; torrents + fast-resume included |
| `/var/lib/mealie` | john:users 0755 | mealie.nix tmpfiles | canonical | restic jehoel | |
| `/var/lib/syncthing` | john:users 0755 | syncthing-lead.nix tmpfiles | canonical | restic jehoel | device identity + kp-vault (0700) + st/bookmarks/work-collab |
| `/var/lib/acme` | root:nginx | upstream acme | derived | — | re-issue via DNS-01 wildcard |
| `/var/lib/bluetooth`, `/var/lib/nginx` | root | upstream services | derived | — | re-pair / regenerate |
| john dot-state: `.config/{chromium,nyxt,keepassxc,zoom,protonmail,jotter,herdr,collie}`, `.local/state/{keepassxc,collie,jotter}`, `.local/share/{nyxt,protonmail,intelli-shell,zoxide,herdr,jupyter,tuicr}`, `.pi`, `.prime`, `.agents`, `.zoom`, `.password-store`, `.gnupg`, `.funes`, `.cache/huggingface` | john:users | first use; activation install -d (pi/prime/agents/collie); keepass/nyxt C+ seeds | canonical | **none** | re-login / re-pair / re-index cost; backup candidates (follow-up, not this change) |

## raphael

No restic job on this host — durability is Syncthing replication (hub:
arariel) plus pushing work early.

| Path | Owner:group mode | Creator | Class | Backup | Notes |
|---|---|---|---|---|---|
| `/home/john/{src,vault,data}` | john:users 0755 | dev-dirs.nix tmpfiles | canonical | none (push early) | vault content partially replicated via syncthing-follow |
| `/home/john/reference-repos` | john:users 0755 | raphael configuration.nix tmpfiles | canonical | none | re-clone |
| `/var/lib/syncthing` (+ st, kp-vault, bookmarks) | john:users | syncthing-follow.nix tmpfiles | canonical | replicated from arariel | follow enrollment: PNT-B96V |
| `/var/lib/flatpak`, `.local/share/flatpak`, `.var/app` | root / john | upstream flatpak tmpfiles + first use | derived | — | reinstall apps |
| desktop dot-state (nyxt, keepassxc, …) | john:users | first use / C+ seeds | canonical | **none** | same gap as jehoel |

## arariel

One bucket, per-concern repos (independent passwords/retention).

| Path | Owner:group mode | Creator | Class | Backup | Notes |
|---|---|---|---|---|---|
| `/home/john/vault/sb` | john:users 0755 | syncthing-lead.nix tmpfiles | canonical | restic arariel-sb | synced with jehoel; .git single-writer jehoel |
| `/home/john/.local/state/aven` | john:users | aven first use | canonical | restic arariel-aven | sync-server storage (ciphertext only elsewhere) |
| `/var/lib/syncthing` | john:users 0755 | syncthing-lead.nix tmpfiles | canonical | restic arariel-syncthing | hub identity + folders |
| `/etc/ssh` | root:root | NixOS activation + sshd first boot | canonical | restic arariel-syncthing | host key = sops age identity |
| `/home/john/.etude` | john:users | etude first use | canonical | restic arariel-etude | SQLite + media |
| `/var/lib/terramentor/data` | john:users 0700 | terramentor.nix tmpfiles | canonical | restic arariel-terramentor | DB + secrets.json + vault |
| `/var/lib/{etude,terramentor}/app` | john:users 0755 | etude/terramentor.nix tmpfiles | derived | — | rebuild via just recipes |
| `/var/lib/nginx`, `/var/lib/acme` | root | upstream | derived | — | re-issue certs |

## One-time seeds

`rg -n IMPERATIVE modules/` is the authoritative list (radicle identity,
collie phone pairing, herdr agent integrations, syncthing enrollment,
zsh chsh, work-Mac bootstrap). Inventory rows reference them in the
creator column.
