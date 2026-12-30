{ self, inputs, ... }:
{
  flake.nixosConfigurations.arariel = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [ self.nixosModules.ararielConfiguration ];
  };
}
