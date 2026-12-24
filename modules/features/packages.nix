{ self, ... }:
let
  # One list for every operating system; entries a platform cannot build are
  # guarded in place. Utility scripts from scripts.nix ride along as flake
  # packages — also reachable with `nix run .#<name>`.
  packageList =
    pkgs:
    with pkgs;
    [
      # ── Core ──
      curl
      wget
      vim
      unzip

      # ── Nix / config tooling (just lint needs statix/deadnix/markdownlint-cli2 on PATH) ──
      age
      deadnix
      direnv
      markdownlint-cli2
      nh
      sops
      ssh-to-age
      statix
      tldr
      tre-command

      # ── Dev ──
      ast-grep # no `sg` alias: /run/wrappers/bin/sg is NixOS's setgroups wrapper
      bat
      bun
      fd
      fzf
      git
      hugo
      jq
      just
      nodejs
      pandoc
      ripgrep
      uv
      yazi
      yq

      # ── Android fleet (provisioning; see android/README.md) ──
      android-tools

      # ── Media ──
      ffmpeg
    ]
    ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
      ghostty.terminfo
    ]
    ++ builtins.attrValues (
      let
        flakePackages = self.packages.${pkgs.stdenv.hostPlatform.system} or { };
      in
      # The work host gets neither jj, nor the tailnet-only review tool, nor
      # gh (its VCS is Bitbucket — there is no GitHub account to serve),
      # nor okf (its Go-module fetch cannot pass the company's TLS
      # interception from inside a build sandbox).
      if pkgs.stdenv.hostPlatform.isDarwin then
        builtins.removeAttrs flakePackages [
          "jj"
          "plannotator"
          "gh"
          "okf"
        ]
      else
        flakePackages
    );
  module =
    { pkgs, ... }:
    {
      environment.systemPackages = packageList pkgs;
    };
in
{
  flake.nixosModules.packages = module;
  flake.darwinModules.packages = module;
}
