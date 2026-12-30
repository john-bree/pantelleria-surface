_: {
  flake.nixosModules.dev-dirs = _: {
    # Directory creation
    systemd.tmpfiles.rules = [
      "d /home/john/vault              0755 john users - -"
      "d /home/john/src                0755 john users - -"
      "d /home/john/data               0755 john users - -"
    ];

  };

  # darwin: the home is persistent — just the directory.
  flake.darwinModules.dev-dirs =
    { config, lib, ... }:
    let
      user = config.system.primaryUser;
      home = config.system.primaryUserHome;
    in
    {
      # nix-darwin skips custom-named activationScripts; use extraActivation.
      system.activationScripts.extraActivation.text = lib.mkAfter ''
        install -d -m 0755 -o ${user} -g "$(id -gn ${user})" ${home}/src
      '';
    };
}
