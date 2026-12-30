{ self, inputs, ... }:
let
  # pkgs is created here, as on the NixOS hosts: the one unfree package
  # (Chrome) is admitted at creation time, where only it can be.
  pkgs = import inputs.nixpkgs {
    system = "aarch64-darwin";
    config.allowUnfreePredicate = pkg: pkgs.lib.getName pkg == "google-chrome";
    overlays = [
      # The company network TLS-intercepts, and build sandboxes validate
      # against nixpkgs' CA bundle rather than the Mac's keychain, so every
      # in-build download fails on the certificate. With no CA bundle,
      # fetchurl passes curl --insecure — its own documented mode, safe
      # because fixed-output fetches are verified by content hash.
      (_: prev: { fetchurl = prev.fetchurl.override { cacert = null; }; })
    ];
  };
in
{
  # Evaluation-only from the Linux hosts: nothing cross-builds here, and the
  # machine switches itself (see configuration.nix).
  flake.darwinConfigurations.work = inputs.nix-darwin.lib.darwinSystem {
    inherit pkgs;
    modules = [ self.darwinModules.workConfiguration ];
  };
}
