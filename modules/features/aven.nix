# Aven — local-first task manager for power users and agents (raine/aven).
# Rust + SQLite from numtide/llm-agents.nix (not in nixpkgs). Taskdog's
# successor — taskdog was decommissioned 2026-10-25; its final DB is
# archived at ~/vault/archive/taskdog/ (restic-backed).
#
# Split of concerns (ledger: ~/vault/sb/agent-tooling.md):
#   aven = personal/cross-project task tracking (the taskdog job)
#   td   = per-repo session handoff (marcus/td, td.nix)
#
# Config: fully declarative — avenConfig is rendered to /etc/aven/config.yaml,
# symlinked to ~/.config/aven/config.yaml at activation. NOT in
# preservation: runtime writes replace the symlink and are discarded at
# the next switch/reboot. The client-side `aven daemon install` step
# (systemd user unit in ~/.config/systemd/user/) is a declarative unit
# here (aven-daemon below); raphael enables it when it pairs.
#
# Data: one SQLite db per host at ~/.local/state/aven/db.sqlite (plus WAL
# sidecars), preserved below. Repositories map to
# projects (Jira-style IDs); workspaces can route directories. `aven
# doctor` from a directory shows the active db/workspace/project.
#
# Multi-device: E2E-encrypted sync through a self-hosted `aven server`
# (same binary). Server on jehoel behind nginx (aven.otwell.dev),
# phones pair via the aven mobile apps.
# The server stores ciphertext only; it is NOT a backup.
#
# Agent-side integration (aven skill install --agent pi, the aven-prime.ts
# pi session extension, hermes guidance) is deliberately NOT wired here —
# it belongs to the skills/AGENTS.md backlog (taskdog #138), to land
# together with the gtd-* skill rewrite when taskdog migrates.
#
# One-time imperative step on jehoel (before the service first starts):
#   runuser -u john -- env HOME=/home/john aven server setup \
#     --url https://aven.otwell.dev
# `server setup` prepares the storage with the public URL baked in and
# prints a setup invitation (expires in 1h; re-run for a fresh one when
# the first device — the taskdog migration host — is ready to claim sync).
# Without setup the service restart-loops ("prepare storage with server
# setup first").
{
  inputs,
  ...
}:
let
  # Deliberately minimal — only settings we actively choose; everything else
  # stays at aven's built-in defaults (see `aven config init` for the full
  # schema). Durable changes belong here, not in `aven config set`. Only
  # sync differs per operating system: the work host keeps its task state
  # local.
  avenConfig = syncEnabled: {
    sync.enabled = syncEnabled;
    update.automatic_checks = false;
  };
in
{
  flake.nixosModules.aven =
    {
      config,
      options,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.aven-sync;
      cfg-daemon = config.services.aven-daemon;
      # Numeric ids: activation runs in the initrd, where user names don't resolve
      johnUid = toString config.users.users.john.uid;
      usersGid = toString config.users.groups.users.gid;
      inherit (pkgs.stdenv.hostPlatform) system;
      aven = inputs.llm-agents.packages.${system}.aven;

      domain = "aven.otwell.dev";
    in
    {
      options.services.aven-sync.enable = lib.mkEnableOption "the aven sync server (one host only; jehoel)";
      options.services.aven-daemon.enable = lib.mkEnableOption "the aven client sync daemon (any host paired with aven.otwell.dev)";

      config = lib.mkMerge [
        (
          {
            environment.systemPackages = [ aven ];

            # Declarative config: /etc/aven/config.yaml → ~/.config/aven/config.yaml.
            # Recreated every activation (~/.config is tmpfs), so runtime config
            # writes never outlive a switch.
            environment.etc."aven/config.yaml".source = (pkgs.formats.yaml { }).generate "aven-config.yaml" (
              avenConfig true
            );
            system.activationScripts.aven-config.text = ''
              install -d -m 700 -o ${johnUid} -g ${usersGid} /home/john/.config/aven
              ln -sfn /etc/aven/config.yaml /home/john/.config/aven/config.yaml
              chown -h ${johnUid}:${usersGid} /home/john/.config/aven/config.yaml
            '';
          }
          # db.sqlite + WAL sidecars, sync server storage, attachments.
          # Config is NOT here — see the declarative symlink above. Only on
          # preservation hosts; plain-root hosts persist the path natively.
          // lib.optionalAttrs (options ? preservation) {
            preservation.preserveAt."/persistent".users.john.directories = [
              ".local/state/aven"
            ];
          }
        )

        (lib.mkIf cfg.enable {
          # User service like taskdog-server (linger is on for john, so it
          # starts at boot). No StateDirectory=: as a user unit HOME is set,
          # so storage lands at ~/.local/state/aven/server/sync-server.sqlite
          # — the exact path `aven server setup` writes from john's shell.
          systemd.user.services.aven-sync = {
            description = "Aven sync server (E2E-encrypted task sync)";
            after = [ "network.target" ];
            wantedBy = [ "default.target" ];
            serviceConfig = {
              ExecStart = "${aven}/bin/aven server --bind 127.0.0.1:3746";
              Restart = "on-failure";
              RestartSec = "5";
            };
          };

          # Upstream nginx guidance (aventasks.dev/sync/setup): encrypted
          # image chunks and bootstrap batches up to 4 MiB plus framing, and
          # proxy timeouts above aven's 35s request deadline.
          #
          # Tailnet-only (transmission.nix pattern): no public DNS record
          # (deleted 2026-10-24) — the name resolves only on the tailnet via
          # split-DNS, and nginx refuses every other source outright. HTTP-01
          # is dead by design here; TLS is the wildcard DNS-01 cert.
          services.nginx.virtualHosts."${domain}" = lib.mkIf config.services.nginx.enable {
            forceSSL = true;
            useACMEHost = "otwell.dev";
            locations."/" = {
              proxyPass = "http://127.0.0.1:3746";
              extraConfig = ''
                client_max_body_size 8m;
                proxy_send_timeout 40s;
                proxy_read_timeout 40s;
                allow 100.64.0.0/10;
                deny all;
              '';
            };
          };
        })
        # Client-side background sync — declarative replacement for
        # `aven daemon install` (which writes ~/.config/systemd/user/
        # aven-daemon.service imperatively; unit shape mirrored from it:
        # Restart=always/30s, no start limit, default.target). Requires
        # sync.enabled=true (avenConfig) and a paired database
        # (`aven sync setup`); enable per host as it pairs.
        (lib.mkIf cfg-daemon.enable {
          systemd.user.services.aven-daemon = {
            description = "Aven sync daemon";
            after = [ "network.target" ];
            wantedBy = [ "default.target" ];
            startLimitIntervalSec = 0;
            serviceConfig = {
              ExecStart = "${aven}/bin/aven daemon";
              Restart = "always";
              RestartSec = "30";
            };
          };
        })
      ];
    };

  # darwin: the CLI with sync off — the work host keeps its task state local
  # (the sync server is personal infrastructure).
  flake.darwinModules.aven =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      user = config.system.primaryUser;
      home = config.system.primaryUserHome;
    in
    {
      environment = {
        systemPackages = [
          inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.aven
        ];
        etc."aven/config.yaml".source = (pkgs.formats.yaml { }).generate "aven-config.yaml" (
          avenConfig false
        );
      };
      # nix-darwin skips custom-named activationScripts; use extraActivation.
      system.activationScripts.extraActivation.text = lib.mkAfter ''
        install -d -m 0700 -o ${user} -g "$(id -gn ${user})" ${home}/.config/aven
        ln -sfn /etc/aven/config.yaml ${home}/.config/aven/config.yaml
        chown -h ${user}: ${home}/.config/aven/config.yaml
      '';
    };
}
