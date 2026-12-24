# Radicle VM test — the behavioral layer eval/lint cannot reach: boots a real
# NixOS VM with modules/features/radicle.nix and asserts the services start,
# the passphrase door works, and an unclean death does not wedge restarts.
# Run: just vm-test (heavy, QEMU — deliberately not part of just lint).
#
# Scope: service behavior only. Persistence is upstream preservation
# machinery (wiring lives in the host config); node.policy block is an
# imperative step, not declarative config — neither is testable here without
# theater.
{ self, inputs, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    {
      checks.radicle-vm = pkgs.testers.nixosTest {
        name = "radicle-vm";
        nodes.machine =
          { lib, pkgs, ... }:
          {
            imports = [
              self.nixosModules.radicle
              inputs.sops-nix.nixosModules.sops
              inputs.preservation.nixosModules.preservation
            ];

            # The node's pkgs are independent of the flake-wide perSystem
            # pkgs; radicle-node is marked insecure upstream (unencrypted
            # inter-node traffic), so the permit must exist here too.
            # Predicate, not a version pin — a bump must not break the test.
            nixpkgs.pkgs = import inputs.nixpkgs {
              inherit system;
              config = {
                allowUnfree = true;
                allowInsecurePredicate = p: p.pname == "radicle-node";
              };
            };

            users.users.john = {
              isNormalUser = true;
              group = "users";
            };
            environment = {
              systemPackages = [ pkgs.curl ];
              # VM-only DUMMY age key, decrypting the dummy radicle-test-secrets.yaml
              # (passphrase "vm-test-passphrase"). keyFile rejects store paths, so
              # the key lands via /etc and setupSecrets is ordered after it (the
              # deps extension point sops-nix documents for exactly this).
              # Never reuse this key or secret for anything real.
              etc."radicle-vm-test-age-key".text = ''
                AGE-SECRET-KEY-1TM8VR7QS6FTFFXH8FZJC2Q07VZA7MT07TRK5SH0NDRCFS0M05RNQEW7H2P
              '';
            };
            sops = {
              age = {
                keyFile = "/etc/radicle-vm-test-age-key";
                sshKeyPaths = [ ];
              };
              secrets."radicle-passphrase".sopsFile = lib.mkForce ./radicle-test-secrets.yaml;
            };
            system.activationScripts.setupSecrets.deps = [ "etc" ];

            # No /persistent store in the VM; persistence wiring is a host
            # config concern, not this test's subject.
            preservation.preserveAt."/persistent" = lib.mkForce { };

            systemd = {
              tmpfiles.rules = [ "d /home/john/.radicle 0700 john users -" ];
              # The node cannot run before the identity bootstrap creates
              # ~/.radicle/config.json; the test script mirrors the real
              # first-boot order instead of letting the unit fail-loop at boot.
              services.radicle-node.wantedBy = lib.mkForce [ ];
              services.radicle-httpd.wantedBy = lib.mkForce [ ];
            };
          };
        testScript = ''
          from datetime import timedelta

          # The passphrase door end-to-end: identity bootstrap as john through
          # the sops-rendered env (the same path the git-remote-rad shim uses).
          # This is the imperative first-boot step from radicle.nix — the node
          # needs the config.json it creates before it can start.
          machine.succeed(
              "runuser -l john -c 'set -a; . /run/secrets/rendered/radicle-env; set +a; "
              "rad auth --alias vmtest'"
          )
          machine.succeed("runuser -l john -c 'rad self' | grep -q did:key")

          machine.succeed("systemctl start radicle-node.service radicle-httpd.service")
          machine.wait_for_unit("radicle-node.service")
          machine.wait_for_unit("radicle-httpd.service")
          machine.succeed("systemctl show -p User --value radicle-node.service | grep -q john")
          # Any HTTP response proves httpd listens; the API's content shape is
          # upstream's business, not this config's.
          machine.wait_until_succeeds(
              "curl -s -o /dev/null http://127.0.0.1:8080/api/v1/repos",
              timeout=timedelta(seconds=60),
          )

          # Unclean death leaves a stale control.sock; the ExecStartPre fuser
          # guard must clear it so Restart=on-failure recovers. NRestarts is
          # the deterministic signal — the failed state can pass between polls.
          restarts = machine.succeed(
              "systemctl show -p NRestarts --value radicle-node.service"
          ).strip()
          machine.succeed("systemctl kill -s KILL radicle-node.service")
          machine.wait_until_succeeds(
              f"test $(systemctl show -p NRestarts --value radicle-node.service) -gt {restarts}",
              timeout=timedelta(seconds=60),
          )
          machine.wait_until_succeeds(
              "systemctl is-active radicle-node.service", timeout=timedelta(seconds=60)
          )
        '';
      };
    };
}
