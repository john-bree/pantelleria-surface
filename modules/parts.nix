{ lib, ... }:
let
  inherit (lib) mkOption types;
  # Outputs flake-parts does not know. The `flake` submodule's freeformType is
  # `unique raw`, so an undeclared output can only be defined once — each host
  # defining its own chunk would collide. `lazyAttrsOf raw` (like flake-parts
  # does for nixosConfigurations) lets the module system merge across files.
  rawOutput = mkOption {
    type = types.lazyAttrsOf types.raw;
    default = { };
  };
in
{
  options.flake = {
    nixOnDroidModules = rawOutput;
    nixOnDroidConfigurations = rawOutput;
    darwinModules = rawOutput;
    darwinConfigurations = rawOutput;
  };

  # aarch64-darwin (the work MacBook) is evaluation-only from the Linux hosts:
  # nothing cross-builds here, but the darwin packages attribute must still
  # evaluate (`nix flake check --all-systems`, and the darwin host reads its
  # wrapped packages from it) — hence the isLinux guards on Linux-only ones.
  config.systems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];
}
