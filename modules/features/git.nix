{ lib, ... }:
let
  # Shared by both operating systems. The user identity is per host: the
  # NixOS hosts carry John's here; the work host renders its own from sops
  # into ~/.gitconfig, which outranks the system file.
  gitConfig = [
    {
      core = {
        editor = "hx";
        pager = "delta";
      };
      delta = {
        line-numbers = true;
        navigate = true;
        side-by-side = true;
      };
      init.defaultBranch = "main";
      interactive.diffFilter = "delta --color-only";
      pull.rebase = false;
      alias.lg = "log --graph --pretty=format:'%Cred%h%Creset -%C(yellow)%d%Creset %s %Cgreen(%cr) %C(bold blue)<%an>%Creset' --abbrev-commit";
    }
  ];
  # The credential helper differs per host and is appended there.
  toGitconfig = extra: lib.concatMapStringsSep "\n" lib.generators.toGitINI (gitConfig ++ extra);
in
{
  flake.nixosModules.git =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.delta ];

      programs.git = {
        enable = true;
        config = gitConfig ++ [
          # gh's stock helper serves the single configured gh account
          # (see gh.nix) — git push/pull over https needs nothing else.
          {
            credential.helper = [ "!gh auth git-credential" ];
          }
          {
            user = {
              name = "John Otwell";
              email = "john@otwell.dev";
            };
          }
        ];
      };
    };

  flake.darwinModules.git =
    { pkgs, ... }:
    {
      environment = {
        # No credential helper: Bitbucket is reached over SSH with the key
        # john registers by hand. HTTPS links copied from Bitbucket's UI are
        # rewritten, so no clone ever asks for a token.
        etc."gitconfig".text = toGitconfig [
          { url."git@bitbucket.org:".insteadOf = "https://bitbucket.org/"; }
          # nixpkgs git trusts only its built-in CA bundle, not the macOS
          # keychain; the company TLS-intercepts. Same keychain-derived bundle
          # Nix uses (nix-qol.nix), rebuilt at every activation.
          { http.sslCAInfo = "/etc/nix/ca-bundle.pem"; }
        ];
        systemPackages = [ pkgs.delta ];
      };
    };
}
