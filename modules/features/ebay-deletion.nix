# eBay Marketplace Account Deletion endpoint.
#
# Gates the production keyset: eBay won't activate production API keys
# until a "Marketplace Account Deletion/Closure Notifications" endpoint
# passes challenge validation (GDPR-style third-party data deletion
# compliance — see the personal-resale skill for context).
#
# GET  /ebay-deletion?challenge_code=X
#   -> 200 {"challengeResponse": sha256hex(challenge_code + token + endpoint_url)}
#      (concatenation order and the exact URL string are binding)
# POST /ebay-deletion  -> 200, payload+signature logged to the journal
#      (ack fast, review later; for a self-use app the only data
#      subject is the seller themselves)
#
# Same vhost pattern as silverbullet: nginx + ACME in front,
# plain-http service behind. arariel hosts it (static public IP — the
# one vhost that MUST be public: eBay's servers call it).
#
# DNS: deletion.otwell.dev is a STATIC A record at arariel's IP (no
# ddclient). The endpoint URL string is binding for the challenge hash
# and unchanged by the move.
_: {
  flake.nixosModules.ebayDeletion =
    {
      config,
      options,
      lib,
      pkgs,
      ...
    }:
    let
      domain = "deletion.otwell.dev";
      port = 8647;

      # flakeIgnore: the repo formatter is ruff (treefmt.nix); writePython3's
      # build-time flake8 gate enforces stock PEP8, which disagrees with ruff
      # on wrapped lines (E501 length, W503/E203 operator placement). Style
      # is ruff's call here; flake8 still catches everything non-style.
      script = pkgs.writers.writePython3 "ebay-deletion-endpoint" {
        flakeIgnore = [
          "E501"
          "E203"
          "W503"
          "W504"
        ];
      } (builtins.readFile ./ebay_deletion_endpoint.py);
    in
    {
      options.services.ebayDeletion = {
        enable = lib.mkEnableOption "eBay Marketplace Account Deletion endpoint (deletion.otwell.dev)";
      };

      config = lib.mkIf config.services.ebayDeletion.enable (
        {
          sops.secrets.ebay-verification-token = {
            sopsFile = ./secrets.yaml;
          };

          systemd.services.ebay-deletion = {
            description = "eBay Marketplace Account Deletion endpoint";
            after = [ "sops-nix.service" ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              ExecStart = "${script}";
              # systemd (root) copies the root-only sops file into
              # /run/credentials/ owned by the dynamic user — the designed
              # way to hand secrets to DynamicUser services.
              LoadCredential = [
                "ebay-token:${config.sops.secrets.ebay-verification-token.path}"
              ];
              Environment = [
                "EBAY_ENDPOINT_URL=https://${domain}/ebay-deletion"
                "PORT=${toString port}"
                "EBAY_VERIFICATION_TOKEN_FILE=/run/credentials/ebay-deletion.service/ebay-token"
              ];
              DynamicUser = true;
              Restart = "on-failure";
              RestartSec = "5";
              NoNewPrivileges = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
            };
          };

          # Listing photos dir — plain-root hosts create it here; on
          # preservation hosts the bind below carries it across boots.
          systemd.tmpfiles.rules = [
            "d /var/lib/ebay-photos 0755 john users"
          ];

          # Public HTTPS entry — wildcard DNS-01 cert (both hosts run
          # acme-wildcard; no HTTP-01/port-80 dependency).
          services.nginx.virtualHosts."${domain}" = lib.mkIf config.services.nginx.enable {
            forceSSL = true;
            useACMEHost = "otwell.dev";
            locations = {
              # Listing photos for eBay Sell API imageUrl ingestion (eBay
              # fetches + re-hosts; random filenames, short exposure window).
              "/photos/" = {
                alias = "/var/lib/ebay-photos/";
                extraConfig = ''
                  autoindex off;
                  gzip off;
                '';
              };
              "/ebay-deletion" = {
                proxyPass = "http://127.0.0.1:${toString port}";
                # Host header comes from recommendedProxySettings — repeating
                # it here would emit a duplicate (nginx accumulates).
                extraConfig = ''
                  proxy_read_timeout 30s;
                '';
              };
            };
          };
        }
        # Listing photos survive reboots on tmpfs-root hosts.
        // lib.optionalAttrs (options ? preservation) {
          preservation.preserveAt."/persistent".directories = [
            { directory = "/var/lib/ebay-photos"; }
          ];
        }
      );
    };
}
