# Zoom — video conferencing client (zoom-us in nixpkgs; unfree, allowed at
# pkgs creation in each host's default.nix). No wrapper/config injection:
# zoom manages its own state (disk-backed). Recordings (~/Zoom) persist
# but are not restic-covered — add a path if recording meetings ever
# becomes a thing.
{
  flake.nixosModules.zoom =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.zoom-us ];
    };
}
