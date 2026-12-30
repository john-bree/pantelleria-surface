# Repo initialization is manual (initialize = false; restic 0.17+ treats
# re-init as fatal). For a new repo:
#   sudo restic-<host> init          (single-job host)
#   sudo restic-<host>-<job> init    (multi-job host)
# The wrapper sources the sops env template automatically.
# Arariel's deployed key carries listBuckets (2026-12-28), so init works
# with the deployed key — no temp-key ceremony for new repos. Jegoel's
# append-only key lacks listBuckets: B2 then answers 403-not-404 for
# missing objects and init refuses (restic skill, provisioning.md).
# Deployed B2 keys are append-only (no deleteFiles): prune/forget runs
# manually with a delete-capable key — minted on demand via the B2 API
# (restic skill, "On-demand prune key"), never stored on a host or in sops.
#
# Uriel (was thoth) — being decommissioned; its restic config + B2 keys
# were removed when the sops keys were dropped; it no longer
# imports this module. Raphael has no backup provisioned (its corpus-era
# puck-* sops keys are gone); when it needs restic, create a
# bucket + raphael-* keys and add a hostConfig entry.
_: {
  flake.nixosModules.restic =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.sops) secrets templates;
      p = config.sops.placeholder;
      inherit (config.networking) hostName;

      secrets-opts = {
        owner = "john";
        sopsFile = ./secrets.yaml;
      };

      # host -> jobs. One job = one restic repo = one backup unit/wrapper.
      # A job keyed by the hostname keeps the bare restic-<host> name;
      # other keys become restic-<host>-<job>.
      hostConfig = {
        # Jehoel — server + desktop.
        # Paths previously self-registered by service modules via
        # mortlake.restic.paths; now listed here directly.
        jehoel.jehoel = {
          repository = "s3:s3.us-east-005.backblazeb2.com/jehoel-restic";
          passwordSecret = "jehoel-restic-password";
          paths = [
            # SSH host keys (sops-nix age key source for secrets.yaml),
            # machine-id, NM connections — not all of /etc: activation-
            # generated files (passwd hashes) stay out of offsite backups.
            "/etc/ssh"
            "/etc/machine-id"
            "/etc/NetworkManager"
            "/home/john/data"
            "/home/john/vault"
            "/home/john/src"
            "/home/john/.ssh"
            # Shell history DB
            "/home/john/.local/share/atuin"
            # Aven task DB (db.sqlite + WAL) and the sync-server storage
            # (server/sync-server.sqlite) — the sync server itself holds
            # only ciphertext, so this host's copy is the only real backup
            # until other devices join sync.
            "/home/john/.local/state/aven"
            # pi/prime-agent session transcripts — canonical source for the
            # funes pi spool (the memory itself is derived).
            "/home/john/.pi"
            # OpenCodeReview session transcripts (the review record);
            # config.json/rule.json re-deploy at activation; raw/ wire logs age out (30d)
            "/home/john/.opencodereview/sessions"
            # Radicle node: DID key, node database, tracked repo storage
            "/home/john/.radicle"
            # Hermes gateway state: state.db, sessions,
            # skills, cron jobs, scripts, watcher-state. The pm tool store
            # (tools/), caches, and logs are replaceable and excluded below.
            "/var/lib/hermes"
            # funes cross-agent episodic memory (Lance dataset + spool);
            # rebuildable from transcripts, but transcripts can be lost —
            # back the memory itself.
            "/var/lib/funes"
            # gno declarative memory + vault search. The memoryManaged
            # collection (/var/lib/gno/memory) is canonical markdown and
            # config/ is tiny; the SQLite index (data/) rebuilds from the
            # facts and the model downloads (cache/) re-fetch — both
            # excluded below.
            "/var/lib/gno"
            "/var/lib/jellyfin"
            "/var/lib/transmission"
            "/var/lib/mealie"
            # Syncthing hub: device identity/config AND the keepass vault
            # (vault/ + its staggered-version history ride along).
            "/var/lib/syncthing"
          ];
          # Media and downloaded data are replaceable; configs, metadata,
          # torrent files (.config/transmission-daemon/torrents) and
          # fast-resume state are small and included.
          exclude = [
            "*.tmp"
            "/var/lib/hermes/.hermes/tools"
            "/var/lib/hermes/.hermes/cache"
            "/var/lib/hermes/.hermes/logs"
            "/var/lib/hermes/.hermes/installs"
            "/var/lib/gno/data"
            "/var/lib/gno/cache"
            "/var/lib/jellyfin/library"
            "/var/lib/jellyfin/transcodes"
            "/var/lib/transmission/Downloads"
            "/var/lib/transmission/.incomplete"
            # Rebuildable build artifacts dwarf their source trees
            # (muninn's target/ alone is 56G of debug output) — back up
            # source, not compiler output.
            "/home/john/src/*/target"
            "/home/john/src/*/node_modules"
          ];

          # Phoenix's SQLite store is live during the nightly snapshot —
          # a raw copy of a WAL-active database can be torn.
          backupPrepareCommands = [ "systemctl stop phoenix.service" ];
          backupCleanupCommands = [ "systemctl start phoenix.service" ];
        };

        # Arariel — services VPS. Repo per concern as subpaths of one
        # bucket: independent passwords, retention, and blast radius,
        # one credential pair.
        arariel = {
          sb = {
            repository = "s3:s3.us-east-005.backblazeb2.com/arariel-restic/sb";
            passwordSecret = "arariel-sb-restic-password";
            paths = [ "/home/john/vault/sb" ];
            exclude = [ "*.tmp" ];
          };
          aven = {
            repository = "s3:s3.us-east-005.backblazeb2.com/arariel-restic/aven";
            passwordSecret = "arariel-aven-restic-password";
            paths = [ "/home/john/.local/state/aven" ];
            exclude = [ "*.tmp" ];
          };
          syncthing = {
            repository = "s3:s3.us-east-005.backblazeb2.com/arariel-restic/syncthing";
            passwordSecret = "arariel-syncthing-restic-password";
            paths = [
              "/var/lib/syncthing"
              # Host identity rides the identity repo: the SSH host key is
              # the sops age-key source — losing it undecrypts everything.
              "/etc/ssh"
            ];
            exclude = [ "*.tmp" ];
          };
          etude = {
            repository = "s3:s3.us-east-005.backblazeb2.com/arariel-restic/etude";
            passwordSecret = "arariel-etude-restic-password";
            paths = [ "/home/john/.etude" ];
            exclude = [ "*.tmp" ];
          };
          terramentor = {
            repository = "s3:s3.us-east-005.backblazeb2.com/arariel-restic/terramentor";
            passwordSecret = "arariel-terramentor-restic-password";
            # data/ holds the DB, terramentor.secrets.json and vault/;
            # app/ + web-dist/ are re-derivable via the just recipes.
            paths = [ "/var/lib/terramentor/data" ];
            exclude = [ "*.tmp" ];
          };
        };
      };

      jobs = hostConfig.${hostName} or (throw "restic: no backup config for host '${hostName}'");
    in
    {
      config = {
        sops = {
          secrets = {
            "jehoel-restic-password" = secrets-opts;
            "jehoel-b2-access-key-id" = secrets-opts;
            "jehoel-b2-secret-access-key" = secrets-opts;
            "arariel-b2-access-key-id" = secrets-opts;
            "arariel-b2-secret-access-key" = secrets-opts;
            "arariel-sb-restic-password" = secrets-opts;
            "arariel-aven-restic-password" = secrets-opts;
            "arariel-syncthing-restic-password" = secrets-opts;
            "arariel-etude-restic-password" = secrets-opts;
            "arariel-terramentor-restic-password" = secrets-opts;
          };
          templates = {
            "jehoel-restic-b2-env" = {
              content = ''
                AWS_ACCESS_KEY_ID=${p.jehoel-b2-access-key-id}
                AWS_SECRET_ACCESS_KEY=${p.jehoel-b2-secret-access-key}
              '';
              owner = "john";
            };
            "arariel-restic-b2-env" = {
              content = ''
                AWS_ACCESS_KEY_ID=${p.arariel-b2-access-key-id}
                AWS_SECRET_ACCESS_KEY=${p.arariel-b2-secret-access-key}
              '';
              owner = "john";
            };
          };
        };

        services.restic.backups = lib.mapAttrs' (
          job: cfg:
          lib.nameValuePair (if job == hostName then hostName else "${hostName}-${job}") {
            inherit (cfg) repository;
            inherit (cfg) paths;
            inherit (cfg) exclude;
            passwordFile = secrets."${cfg.passwordSecret}".path;
            environmentFile = templates."${hostName}-restic-b2-env".path;

            # Hosts with live file stores (Phoenix SQLite) bracket the
            # snapshot with service stop/start; empty on hosts without.
            backupPrepareCommand = lib.concatStringsSep "\n" (cfg.backupPrepareCommands or [ ]);
            backupCleanupCommand = lib.concatStringsSep "\n" (cfg.backupCleanupCommands or [ ]);

            initialize = false;

            extraBackupArgs = [ "--verbose" ];

            timerConfig = {
              OnCalendar = "daily";
              Persistent = true;
              RandomizedDelaySec = "30m";
            };

            createWrapper = true;
          }
        ) jobs;

        # Run as root (the NixOS default). Root reads all backup paths,
        # all sops secrets (bypasses file perms), and the cache directory
        # without permission issues. The `restic-<host>` wrapper still works
        # for manual use: `sudo restic-jehoel snapshots`.
        # Previous User=john override caused: polkit access denied on
        # systemd-inhibit, cache permission denied panics, and would fail
        # on any root-owned backup path.

        environment.systemPackages = [ pkgs.restic ];
      };
    };
}
