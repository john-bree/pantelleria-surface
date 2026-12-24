{ self, ... }:
{
  flake.nixosModules.ararielConfiguration =
    { pkgs, ... }:
    {
      imports = [
        self.nixosModules.ararielHardware
        self.nixosModules.ararielDisko
        self.nixosModules.clock
        self.nixosModules.network
        self.nixosModules.john
        self.nixosModules.sops
        self.nixosModules.nix-qol

        # Ingress: tailnet-only vhosts land with their service modules;
        # the wildcard DNS-01 cert covers them (no public records).
        self.nixosModules.nginx
        self.nixosModules.acme-wildcard

        # Syncthing hub (staging: overlap with jehoel's lead until the
        # spoke re-point + demotion in tasks 5-6).
        self.nixosModules.syncthing-lead

        # Services (pre-cutover: DNS still points at jehoel; verified
        # via --resolve against the tailnet IP).
        self.nixosModules.silverbullet
        self.nixosModules.aven
        self.nixosModules.ebayDeletion
        self.nixosModules.etude
        self.nixosModules.terramentor

        # Backups: repos + append-only key provisioned pre-install;
        # per-concern jobs defined in restic.nix hostConfig.
        self.nixosModules.restic
      ];

      services = {
        # Aven sync server (moved from jehoel; storage copied with the
        # server stopped — clients keep the URL and pairing).
        aven-sync.enable = true;
        # The one PUBLIC vhost: eBay's servers call the deletion endpoint.
        # Other vhosts still deny non-tailnet sources at the nginx layer.
        ebayDeletion.enable = true;
        etude.enable = true;
        terramentor.enable = true;
      };

      networking = {
        hostName = "arariel";
        # Provider hands out a static /26, no DHCP.
        useDHCP = false;
        interfaces.eth0.ipv4.addresses = [
          {
            address = "107.175.144.224";
            prefixLength = 26;
          }
        ];
        defaultGateway = "107.175.144.193";
        nameservers = [
          "8.8.8.8"
          "1.1.1.1"
        ];
        firewall.allowedTCPPorts = [
          22
          443
        ];
      };

      # Plain persistent root — no preservation/tmpfs on a 2G VPS.
      zramSwap = {
        enable = true;
        memoryPercent = 50;
      };

      # 30G disk: keep the store from filling it. jehoel is the build host
      # (1vCPU/2G here vs its desktop-class box); cache.otwell.dev already
      # arrives via nix-qol's substituters. Nix falls back to local builds
      # when the builder is unreachable — the VPS never hard-depends on
      # home uptime for a rebuild.
      nix = {
        gc = {
          automatic = true;
          dates = "weekly";
          options = "--delete-older-than 14d";
        };
        distributedBuilds = true;
        buildMachines = [
          {
            hostName = "100.102.3.8";
            sshUser = "john";
            # arariel's identity key; john is a trusted-user on jehoel and
            # this key is in its authorizedKeys.
            sshKey = "/etc/ssh/ssh_host_ed25519_key";
            system = "x86_64-linux";
            maxJobs = 2;
            speedFactor = 2;
            supportedFeatures = [
              "nixos-test"
              "benchmark"
              "big-parallel"
              "kvm"
            ];
          }
        ];
      };

      # Inline instead of the tailscale feature module: that module carries
      # a preservation entry, and this host has no preservation. Same flags
      # rationale as modules/features/tailscale.nix (accept-dns off; node
      # state lives on the persistent root, so no bind needed).
      # IMPERATIVE (one-time, per fresh machine): sudo tailscale up → approve
      # login URL; disable key expiry for this node in the admin console.
      services.tailscale = {
        enable = true;
        openFirewall = true;
        extraSetFlags = [ "--accept-dns=false" ];
      };

      environment.systemPackages = with pkgs; [
        git
        htop
      ];

      system.stateVersion = "25.11";
    };
}
