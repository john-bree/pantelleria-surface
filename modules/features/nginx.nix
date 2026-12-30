_: {
  flake.nixosModules.nginx = _: {
    services.nginx = {
      enable = true;
      recommendedProxySettings = true;
      commonHttpConfig = ''
        # Tailnet-source flag for identity-header injection (remote
        # auth consumers: jellyfin today, auth-parity vhosts later).
        # 100.64.0.0/10 is the Tailscale CGNAT range.
        geo $tailnet_source {
          default 0;
          100.64.0.0/10 1;
        }
      '';
    };

    security.acme = {
      acceptTerms = true;
      defaults = {
        email = "johnbee@otwell.dev";
        group = "nginx";
      };
    };
  };
}
