{ inputs, ... }:
let
  # Both operating systems install the same binary.
  tdModule =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.td
      ];
    };
in
{
  flake.nixosModules.td = tdModule;
  flake.darwinModules.td = tdModule;
}
