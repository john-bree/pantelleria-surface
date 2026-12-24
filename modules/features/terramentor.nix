# Terramentor — AI course tutor, FSRS-7 (AGPL, github.com/ValeraZSD/terramentor).
#
# Source checkout at /var/lib/terramentor/app, pushed from jehoel (`just
# terramentor-push` — npm ci + vite build off-box; better-sqlite3 is
# native but same arch/node-major on both hosts). Server only on arariel
# (`node server/index.js` serves the built client + API); DATA_DIR keeps
# db + vault + logs out of the replaceable app tree. Restic-backed.
#
# Auth: NONE — the tailnet-only vhost is the gate (auth-parity with
# silverbullet/etude/syncthing GUI). The app password was set once via
# the setup-code API, then disabled the same way (2026-12-20, John's
# call); AUTH_ALLOW_OPEN_REMOTE lifts the app's remote setup wall so
# tailnet requests flow. AI: fully declarative via env overrides —
# OpenAI-compatible wire against QwenCloud (AI_BASE_URL makes the env
# key's origin match, so it is actually sent).
_: {
  flake.nixosModules.terramentor =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.terramentor;
      port = 3001;
      domain = "terramentor.otwell.dev";
    in
    {
      options.services.terramentor.enable = lib.mkEnableOption "the Terramentor tutor server (terramentor.otwell.dev, tailnet-only)";

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ pkgs.nodejs_24 ];

        # qwencloud-api-key is declared by the sops feature module.
        sops.templates.terramentor-env = {
          content = ''
            AI_PROVIDER=openai
            AI_BASE_URL=https://token-plan.maas.qwencloudapi.com/compatible-mode/v1
            AI_MODEL=qwen4-max
            AI_API_KEY=${config.sops.placeholder.qwencloud-api-key}
          '';
          owner = "john";
          restartUnits = [ "terramentor.service" ];
        };

        systemd.tmpfiles.rules = [
          "d /var/lib/terramentor 0755 john users"
          "d /var/lib/terramentor/app 0755 john users"
          "d /var/lib/terramentor/data 0700 john users"
        ];

        systemd.services.terramentor = {
          description = "Terramentor tutor server";
          after = [ "network.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            User = "john";
            Group = "users";
            WorkingDirectory = "/var/lib/terramentor/app";
            ExecStart = "${pkgs.nodejs_24}/bin/node server/index.js";
            EnvironmentFile = config.sops.templates.terramentor-env.path;
            Environment = [
              "PORT=${toString port}"
              "HOST=127.0.0.1"
              "DATA_DIR=/var/lib/terramentor/data"
              # No app password: the tailnet vhost is the auth. Lifts the
              # remote setup wall; with auth disabled every request passes.
              "AUTH_ALLOW_OPEN_REMOTE=1"
              # Host-header gate (DNS-rebinding protection): the vhost name
              # must be listed or every proxied request 403s.
              "ALLOWED_HOSTS=${domain}"
            ];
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
