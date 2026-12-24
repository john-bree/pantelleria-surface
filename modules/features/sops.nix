{ inputs, ... }:
{
  flake.nixosModules.sops =
    { pkgs, ... }:
    {
      imports = [ inputs.sops-nix.nixosModules.sops ];

      environment = {
        systemPackages = [ pkgs.ssh-to-age ];
        sessionVariables.SOPS_AGE_KEY_CMD = "sudo ssh-to-age -private-key -i /etc/ssh/ssh_host_ed25519_key";
      };

      sops = {
        defaultSopsFile = ./secrets.yaml;
        defaultSopsFormat = "yaml";

        age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

        secrets =
          let
            john = {
              owner = "john";
            };
          in
          {
            "exa-api-key" = john;
            "fal-api-key" = john;
            "qwencloud-api-key" = john;
            "glm-api-key" = john;
            "groq-api-key" = john;
            "mistral-api-key" = john;
            "openrouter-api-key" = john;
            "discord-bot-token" = john;
            "discord-allowed-users" = john;
            "discord-home-channel" = john;
            "gh-gist-token" = john;
          };
      };
    };

  # darwin/work: its own file and recipients; the host module sets
  # sops.defaultSopsFile. The age key is generated on the machine — a laptop
  # with Remote Login off has no SSH host key to derive one from.
  flake.darwinModules.sops =
    { config, ... }:
    let
      user = config.system.primaryUser;
    in
    {
      imports = [ inputs.sops-nix.darwinModules.sops ];
      # CLI sops reads the machine key on demand via sudo, mirroring the
      # NixOS hosts' SOPS_AGE_KEY_CMD pattern; the key file stays root-only.
      environment.variables.SOPS_AGE_KEY_CMD = "sudo cat /var/lib/sops-nix/keys.txt";
      sops = {
        defaultSopsFormat = "yaml";
        age = {
          keyFile = "/var/lib/sops-nix/keys.txt";
          generateKey = true;
        };
        secrets =
          let
            owned = {
              owner = user;
            };
          in
          {
            "work-git-name" = owned;
            "work-git-email" = owned;
            "exa-api-key" = owned;
          };
      };
    };
}
