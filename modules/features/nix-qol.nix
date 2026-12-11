{ inputs, lib, ... }:
let
  registry = lib.mapAttrs (_: value: { flake = value; }) inputs;
in
{
  flake.nixosModules.nix-qol =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    {
      nix = {
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];

          # Substituters: own cache (everywhere except the cache host itself —
          # its store already backs the cache, so querying itself is pure
          # overhead and couples its nix to local nginx/ACME health) plus the
          # numtide/llm-agents.nix cache (pi, prime-agent, herdr, funes), declared
          # here so any host consuming the input gets it, not just hosts
          # that happen to import pi.nix.
          extra-substituters =
            (lib.optionals (!config.services.nix-serve.enable) [ "https://cache.otwell.dev" ])
            ++ [ "https://cache.numtide.com" ];
          extra-trusted-public-keys = [
            "cache.otwell.dev:1uNVs/iKY7NnLUcSoS++Zl2+iWl9qw1VuC0Fa5Lkt4I="
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
          ];
        };

        inherit registry;

        settings.nix-path = pkgs.lib.mapAttrsToList (
          key: value: "${key}=${value.to.path}"
        ) config.nix.registry;
      };

      # nix-ld: critical for running pre-built binaries (MCP servers, Pi tools)
      programs.nix-ld = {
        enable = true;
        libraries = with pkgs; [
          stdenv.cc.cc.lib
          zlib
          opus
        ];
      };

      # envfs: provides /usr/bin/env
      services.envfs.enable = true;
    };

  # darwin: no nix-ld, envfs, or jehoel's cache — a company laptop pulls from
  # the public caches only (numtide serves the llm-agents packages).
  flake.darwinModules.nix-qol =
    { config, lib, ... }:
    let
      user = config.system.primaryUser;
    in
    {
      nix = {
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          extra-substituters = [ "https://cache.numtide.com" ];
          extra-trusted-public-keys = [
            "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
          ];
          # nix-darwin runs the daemon and takes over nix.conf at the first
          # switch; without this the primary user could not pass options to
          # the daemon.
          trusted-users = [
            "root"
            user
          ];
          # The company network TLS-intercepts. The daemon nix-darwin runs
          # (nixpkgs Nix) validates against its own CA bundle, which lacks that
          # root; macOS trusts it through the System keychain. The bundle is
          # rebuilt from the keychain below, before the daemon restarts.
          ssl-cert-file = "/etc/nix/ca-bundle.pem";
        };
        inherit registry;
      };

      system.activationScripts.extraActivation.text = lib.mkAfter ''
        caBundle=/etc/nix/ca-bundle.pem
        umask 022
        mkdir -p /etc/nix
        { cat /etc/ssl/cert.pem; /usr/bin/security find-certificate -a -p /Library/Keychains/System.keychain; } > "$caBundle.tmp"
        chmod 0644 "$caBundle.tmp"
        mv -f "$caBundle.tmp" "$caBundle"
      '';
    };
}
