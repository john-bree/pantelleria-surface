{ self, inputs, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    {
      # nixpkgs ghostty is the Linux GTK build; macOS gets ghostty-bin (darwin module below).
      packages = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        ghostty = inputs.wrapper-modules.lib.wrapPackage (
          { config, ... }:
          {
            config = {
              inherit pkgs;
              package = pkgs.ghostty;

              flags."--config-file" = {
                sep = "=";
                data = config.constructFiles.configFile.path;
              };

              constructFiles.configFile = {
                content = builtins.readFile ./ghostty/config.ghostty;
                relPath = "ghostty/config";
              };
            };
          }
        );
      };
    };

  flake.nixosModules.ghostty =
    {
      pkgs,
      config,
      lib,
      ...
    }:
    let
      inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) ghostty;

      # Per-host config overlays, layered on top of the shared baked config.
      # The wrapped package's config.ghostty ends with
      #   config-file = ?/etc/ghostty/host.ghostty
      # (optional include — silently skipped on hosts with no overlay), and
      # later files override earlier ones, so these win.
      hostConfig = {
        jehoel = ./ghostty/jehoel.host.ghostty;
      };
      hostOverlay = hostConfig.${config.networking.hostName} or null;
    in
    {
      environment.systemPackages = [ ghostty ];

      environment.etc = lib.optionalAttrs (hostOverlay != null) {
        "ghostty/host.ghostty".source = hostOverlay;
      };
    };

  # darwin: nixpkgs ships the macOS app as ghostty-bin (the official signed
  # .dmg); nix-darwin links it into /Applications. Same base config — the
  # optional /etc/ghostty/host.ghostty include is simply absent here.
  flake.darwinModules.ghostty =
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
        systemPackages = [ pkgs.ghostty-bin ];
        etc."ghostty/config".source = ./ghostty/config.ghostty;
      };
      # nix-darwin skips custom-named activationScripts; use extraActivation.
      system.activationScripts.extraActivation.text = lib.mkAfter ''
        install -d -m 0755 -o ${user} -g "$(id -gn ${user})" "${home}/Library/Application Support/com.mitchellh.ghostty"
        ln -sfn /etc/ghostty/config "${home}/Library/Application Support/com.mitchellh.ghostty/config"
        chown -h ${user}: "${home}/Library/Application Support/com.mitchellh.ghostty/config"
      '';
    };
}
