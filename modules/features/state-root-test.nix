# Stateful-root cold-boot test — the burned property of unwind-preservation:
# canonical state dirs are created with fleet ownership by declared code
# alone (tmpfiles/StateDirectory), /tmp carries the X11 convention from
# upstream tmpfiles (no custom pins), and no persistence machinery remains.
# Run: just vm-test state-root-vm (heavy, QEMU — not part of just lint).
#
# Scope: directory creation/ownership at cold boot, not service behavior
# (radicle-test covers the service layer). Services are disabled; the
# creators must work without them.
{ self, inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.state-root-vm = pkgs.testers.nixosTest {
        name = "state-root-vm";
        nodes.machine =
          { lib, ... }:
          {
            imports = [
              self.nixosModules.gno
              self.nixosModules.funes
              self.nixosModules.mealie
              self.nixosModules.tailscale
              self.nixosModules.dev-dirs
              inputs.sops-nix.nixosModules.sops
            ];

            users.users.john = {
              isNormalUser = true;
              group = "users";
            };

            # Creators, not services: disable the units so the assertions
            # prove tmpfiles/StateDirectory alone create the dirs.
            systemd.services = {
              mealie.wantedBy = lib.mkForce [ ];
              tailscaled.wantedBy = lib.mkForce [ ];
            };

            # VM-only DUMMY age key decrypting state-root-test-secrets.yaml
            # (funes declares hf-access-token against the real secrets.yaml;
            # mkForce it to the dummy). keyFile rejects store paths, so the
            # key lands via /etc with setupSecrets ordered after it.
            # Never reuse this key or secret for anything real.
            environment.etc."state-root-vm-age-key".text = ''
              AGE-SECRET-KEY-1F7YHCXKE5AR5R7UCHQF4VKX9YM8H6606JMNMY035Q0P4CNEMCVGS3THGVQ
            '';
            sops = {
              age = {
                keyFile = "/etc/state-root-vm-age-key";
                sshKeyPaths = [ ];
              };
              secrets."hf-access-token".sopsFile = lib.mkForce ./state-root-test-secrets.yaml;
            };
            system.activationScripts.setupSecrets.deps = [ "etc" ];
          };
        testScript = ''
          machine.wait_for_unit("multi-user.target")

          # /tmp: upstream tmpfiles carries the X11 convention (root-owned
          # 1777) — the property the deleted niri pins used to force.
          machine.succeed("stat -c '%a %U:%G' /tmp | grep -q '1777 root:root'")

          # Cutover carries over the old subvolume's /tmp: even with wrong
          # ownership, upstream tmpfiles must re-assert the convention
          # (the 2026-10-27 john-owned-/tmp incident class).
          machine.succeed("chown john:users /tmp")
          machine.succeed("systemd-tmpfiles --create")
          machine.succeed("stat -c '%a %U:%G' /tmp | grep -q '1777 root:root'")

          # Declared creators, fleet ownership, services disabled.
          for path, mode, owner in [
              ("/var/lib/gno", "755", "john:users"),
              ("/var/lib/funes", "755", "john:users"),
              ("/var/lib/mealie", "755", "john:users"),
              ("/var/lib/tailscale", "700", "root:root"),
              ("/home/john/data", "755", "john:users"),
              ("/home/john/src", "755", "john:users"),
              ("/home/john/vault", "755", "john:users"),
          ]:
              machine.succeed(
                  f"stat -c '%a %U:%G' {path} | grep -q '{mode} {owner}'"
              )

          # sops wiring works with the dummy key (secret rendered).
          machine.succeed("test -s /run/secrets/hf-access-token")

          # No persistence machinery: no /persistent store, no mount units.
          machine.succeed("test ! -e /persistent")
          machine.succeed("! systemctl list-unit-files | grep -q 'persistent-'")
        '';
      };
    };
}
