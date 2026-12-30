{ self, ... }:
{
  flake.nixosModules.raphaelConfiguration =
    {
      pkgs,
      lib,
      ...
    }:
    {
      imports = [
        self.nixosModules.raphaelHardware
        self.nixosModules.raphaelDisko
        self.nixosModules.dev-dirs
        self.nixosModules.john
        self.nixosModules.clock
        self.nixosModules.network
        self.nixosModules.packages
        self.nixosModules.jupyter
        self.nixosModules.the-aether
        self.nixosModules.nix-qol
        self.nixosModules.nrs
        self.nixosModules.sops
        self.nixosModules.gh
        self.nixosModules.git
        self.nixosModules.zsh
        self.nixosModules.atuin
        self.nixosModules.intellishell
        self.nixosModules.helix
        self.nixosModules.nerd-fonts
        self.nixosModules.niri
        self.nixosModules.greetd
        self.nixosModules.ghostty
        self.nixosModules.chromium
        self.nixosModules.nyxt
        self.nixosModules.zoom
        self.nixosModules.keepass
        self.nixosModules.flatpak
        self.nixosModules.syncthing-follow
        # AI tooling
        self.nixosModules.pi
        self.nixosModules.herdr
        self.nixosModules.aven
        self.nixosModules.td
      ];

      # nixpkgs' flatpak module asserts xdg.portal.enable; niri brings no
      # portal of its own, so the gtk backend serves sandboxed file dialogs.
      xdg.portal = {
        enable = true;
        extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
        config.common.default = [ "gtk" ];
      };

      networking = {
        hostName = "raphael";
        useDHCP = lib.mkDefault true;
        networkmanager.enable = true;
      };

      environment.systemPackages = with pkgs; [
        grim
        slurp
      ];

      # Host-specific home content; src/vault/data come from dev-dirs.nix,
      # flatpak dirs from upstream's tmpfiles.
      systemd.tmpfiles.rules = [
        "d /home/john/reference-repos 0755 john users -"
      ];

      nix.settings.post-build-hook =
        let
          hook = pkgs.writeShellScript "push-to-cache" ''
            ${pkgs.nix}/bin/nix copy --to ssh://john@jehoel $OUT_PATHS || true
          '';
        in
        "${hook}";

      system.stateVersion = "25.11";
    };
}
