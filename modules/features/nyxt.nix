# Nyxt — keyboard-driven Common Lisp browser.
#
# Config shape (live-hackable + declarative), same on NixOS and darwin:
#   /etc/nyxt/config.lisp              pantelleria base (this repo), read-only
#   ~/.config/nyxt/config.lisp         writable overlay: loads the base,
#                                      then whatever hacks are pasted below
#                                      the fold. Seeded once, copy-if-absent
#                                      (tmpfiles C+ on NixOS, activation
#                                      script on darwin), then persisted —
#                                      never clobbers user edits.
#   ~/.config/nyxt/auto-config.<ver>   nyxt's own settings-UI writes; also
#                                      persisted (same directory entry).
# Confirming a hack = move it into nyxt/config.lisp, rebuild, delete it
# from the overlay. Base loads first, overlay forms override.
{ self, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    {
      # Upstream's official Linux build (CEF renderer), hash-pinned like the
      # macOS app below. nixpkgs' nyxt is the 3.x WebKitGTK line; 5.x fetches
      # its Lisp deps via ocicl and nobody has packaged that for nixpkgs.
      # Bump = edit version and hash together — an explicit pin, never a
      # channel refresh.
      packages =
        lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          nyxt = pkgs.appimageTools.wrapType2 rec {
            pname = "nyxt";
            version = "5.3.3";
            src = pkgs.fetchurl {
              url = "https://github.com/atlas-engineer/nyxt/releases/download/${version}/Nyxt-${version}-x86_64.AppImage";
              hash = "sha256-iyx+evvSWjEwcaFvJCI/KNd4njcg8TvHNogesjaXI48=";
            };
            extraInstallCommands =
              let
                contents = pkgs.appimageTools.extract { inherit pname version src; };
              in
              ''
                install -Dm444 ${contents}/nyxt.desktop $out/share/applications/nyxt.desktop
                substituteInPlace $out/share/applications/nyxt.desktop \
                  --replace-fail "Exec=nyxt" "Exec=$out/bin/nyxt"
                install -Dm444 ${contents}/nyxt.png $out/share/icons/hicolor/256x256/apps/nyxt.png
              '';
            meta = {
              description = "Nyxt browser, upstream's official Linux build";
              license = lib.licenses.bsd3;
              platforms = [ "x86_64-linux" ];
              mainProgram = "nyxt";
              sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
            };
          };
        }
        // {
          # Nyxt <-> Chrome/Vanadium bookmark converter (import/export HTML,
          # --self-test). Canonical store is the syncthing "bookmarks" share;
          # NYXT_BOOKMARKS_FILE overrides. flakeIgnore: repo style is ruff's
          # call (same rationale as ebay-deletion.nix).
          nyxt-bookmarks = pkgs.writers.writePython3Bin "nyxt-bookmarks" {
            flakeIgnore = [
              "E501"
              "E203"
              "W503"
              "W504"
            ];
          } (builtins.readFile ./nyxt/nyxt_bookmarks.py);
        };
    };

  flake.nixosModules.nyxt =
    { pkgs, ... }:
    {
      environment = {
        systemPackages = [
          self.packages.${pkgs.stdenv.hostPlatform.system}.nyxt
          self.packages.${pkgs.stdenv.hostPlatform.system}.nyxt-bookmarks
        ];

        etc."nyxt/config.lisp".source = ./nyxt/config.lisp;
        # Kept for inspection; the tmpfiles C+ rule below seeds from the
        # STORE path — C+ from an /etc symlink plants a symlink (read-only)
        # instead of a writable file.
        etc."nyxt/config-seed.lisp".source = ./nyxt/config-seed.lisp;
      };

      # C+ copies only when the destination is absent — first activation
      # seeds the overlay; afterwards the user's file is never touched.
      systemd.tmpfiles.rules = [
        "d /home/john/.config/nyxt 0755 john users - -"
        "C+ /home/john/.config/nyxt/config.lisp 0644 john users - ${./nyxt/config-seed.lisp}"
      ];

      # Overlay + auto-config persistence, plus browser state (tmpfs home).
      preservation.preserveAt."/persistent".users.john.directories = [
        ".config/nyxt"
        ".local/share/nyxt"
      ];
    };

  # darwin: nixpkgs' nyxt is the 3.x WebKitGTK line and webkitgtk is broken on
  # darwin, so the Mac gets upstream's own build — Nyxt 5 on its Chromium
  # Embedded Framework renderer, pinned (the project lists macOS support as
  # in development). Same base config as NixOS: 5.1 resolves user config
  # through uiop:xdg-config-home, i.e. ~/.config/nyxt/config.lisp on macOS too.
  flake.darwinModules.nyxt =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      version = "5.3.3";
      user = config.system.primaryUser;
      home = config.system.primaryUserHome;
      nyxt = pkgs.stdenvNoCC.mkDerivation {
        pname = "nyxt";
        inherit version;
        src = pkgs.fetchurl {
          url = "https://github.com/atlas-engineer/nyxt/releases/download/${version}/Nyxt-${version}-macOS-arm64.app.tar.gz";
          hash = "sha256-bEpL0z/x0DRzLy71V3xC5PtefPzJb4s1t4oZVWdXrT0=";
        };
        sourceRoot = ".";
        nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
        installPhase = ''
          runHook preInstall
          mkdir -p $out/Applications $out/bin
          mv Nyxt.app $out/Applications/
          makeWrapper $out/Applications/Nyxt.app/Contents/MacOS/nyxt $out/bin/nyxt
          runHook postInstall
        '';
        meta = {
          description = "Nyxt browser, upstream's macOS build";
          license = pkgs.lib.licenses.bsd3;
          platforms = [ "aarch64-darwin" ];
          mainProgram = "nyxt";
        };
      };
    in
    {
      environment = {
        systemPackages = [
          nyxt
          self.packages.${pkgs.stdenv.hostPlatform.system}.nyxt-bookmarks
        ];
        etc."nyxt/config.lisp".source = ./nyxt/config.lisp;
      };
      # Copy-if-absent, the darwin twin of the NixOS tmpfiles C+ rule: first
      # activation seeds the overlay, later activations never touch user
      # edits. Absolute paths — activation's PATH is not guaranteed.
      # nix-darwin only runs its built-in activation scripts; a custom name is
      # silently skipped, so append to extraActivation (runs before userLaunchd).
      system.activationScripts.extraActivation.text = lib.mkAfter ''
        /usr/bin/install -d -m 0755 -o ${user} -g "$(/usr/bin/id -gn ${user})" ${home}/.config/nyxt
        if [ ! -e ${home}/.config/nyxt/config.lisp ]; then
          /usr/bin/install -m 0644 -o ${user} -g "$(/usr/bin/id -gn ${user})" \
            ${./nyxt/config-seed.lisp} ${home}/.config/nyxt/config.lisp
        fi
      '';
    };
}
