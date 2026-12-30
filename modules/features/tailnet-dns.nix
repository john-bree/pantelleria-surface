# Tailnet split-DNS resolver. The Tailscale console routes otwell.dev to
# jehoel's tailscale IP (100.102.3.8); this module is what answers there.
# dnsmasq serves *.otwell.dev authoritatively (all names -> this host, where
# nginx binds 0.0.0.0:443 with valid ACME certs) and forwards everything
# else to public resolvers. Bound to lo + tailscale0 only — the LAN keeps
# using the router, and the public zone is untouched for the outside world.
_: {
  flake.nixosModules.tailnet-dns = {
    services.dnsmasq = {
      enable = true;
      settings = {
        # Authoritative answer for the split-DNS domain (dnsmasq covers the
        # bare domain and all subdomains). Migrated services answer with
        # arariel's tailnet IP — more-specific address= beats the wildcard
        # (migrate-services-arariel; rollback = drop these three lines).
        address = [
          "/otwell.dev/100.102.3.8"
          "/sb.otwell.dev/100.110.242.38"
          "/aven.otwell.dev/100.110.242.38"
          "/syncthing.otwell.dev/100.110.242.38"
          "/deletion.otwell.dev/100.110.242.38"
          "/etude.otwell.dev/100.110.242.38"
          "/terramentor.otwell.dev/100.110.242.38"
        ];
        # Never read /etc/resolv.conf — it points at quad-100, whose
        # otwell.dev route leads back here (forwarding loop otherwise).
        no-resolv = true;
        server = [
          "1.1.1.1"
          "9.9.9.9"
          # john.otwell.dev is GitHub Pages, not a jehoel vhost: the
          # more-specific server= beats the wildcard address= above.
          "/john.otwell.dev/#"
        ];
        interface = [
          "lo"
          "tailscale0"
        ];
        # tailscale0 does not exist when dnsmasq starts at boot (tailscaled
        # has not connected yet): bind-dynamic attaches it when it appears;
        # bind-interfaces exits fatally on the missing interface.
        bind-dynamic = true;
        # No DHCP, no hosts-file service — DNS answering only.
        no-hosts = true;
        port = 53;
      };
    };

    # Tailnet clients' quad-100 forwarders reach this over tailscale0.
    networking.firewall.interfaces.tailscale0 = {
      allowedUDPPorts = [ 53 ];
      allowedTCPPorts = [ 53 ];
    };
  };
}
