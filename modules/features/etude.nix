# Etude — flashcards + markdown notes + MCP (AGPL, github.com/Zibhelina/etude).
#
# Source checkout at /var/lib/etude/app, pushed from jehoel (`just
# etude-push` — the Vite build spikes past the VPS's 2G, so it happens
# off-box; all deps are pure JS/wasm, no native ABI issues). Data:
# ~/.etude (SQLite + media), restic-backed.
#
# Auth: NONE — the tailnet-only vhost is the gate (auth-parity with
# silverbullet/syncthing GUI: the tailnet IS the auth). Loopback bind,
# no ETUDE_TOKEN. --allow-host is still required: the app's
# DNS-rebinding protection refuses non-local Host headers without it.
#
# AI: provider slots set via the CLI (settings live in the collection
# DB); the key is read from the env var named in apiKeyEnv.
# IMPERATIVE (one-time, already done 2026-12-20): ai.feedback/ai.decision
# set to QwenCloud via `node src/cli/main.ts settings set` as john; redo
# with the same CLI if the collection is ever reset.
_: {
  flake.nixosModules.etude =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.etude;
      port = 4610;
      domain = "etude.otwell.dev";
    in
    {
      options.services.etude.enable = lib.mkEnableOption "the Etude study server (etude.otwell.dev, tailnet-only)";

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ pkgs.nodejs_24 ];

        # qwencloud-api-key is declared by the sops feature module.
        sops.templates.etude-env = {
          content = ''
            QWENCLOUD_API_KEY=${config.sops.placeholder.qwencloud-api-key}
          '';
          owner = "john";
          restartUnits = [ "etude.service" ];
        };

        systemd.tmpfiles.rules = [
          "d /var/lib/etude 0755 john users"
          "d /var/lib/etude/app 0755 john users"
        ];

        systemd.services.etude = {
          description = "Etude study server";
          after = [
            "network.target"
            "sops-nix.service"
          ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            User = "john";
            Group = "users";
            WorkingDirectory = "/var/lib/etude/app";
            ExecStart = "${pkgs.nodejs_24}/bin/node src/cli/main.ts serve --host 127.0.0.1 --port ${toString port} --allow-host ${domain}";
            EnvironmentFile = config.sops.templates.etude-env.path;
            Restart = "on-failure";
            RestartSec = 5;
          };
        };

        services.nginx.virtualHosts.${domain} = lib.mkIf config.services.nginx.enable {
          forceSSL = true;
          useACMEHost = "otwell.dev";
          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString port}";
            proxyWebsockets = true;
            extraConfig = ''
              allow 100.64.0.0/10;
              deny all;
            '';
          };
        };
      };
    };
}
