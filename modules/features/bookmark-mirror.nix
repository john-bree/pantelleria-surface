# Read-only Chromium mirror of the canonical Nyxt bookmark store.
#
# Chromium reads every *.json in /etc/chromium/policies/managed/ and merges
# them; programs.chromium (chromium.nix) already writes default.json +
# extra.json there. This module adds a DERIVED bookmarks.json carrying the
# ManagedBookmarks policy, regenerated from bookmarks.lisp — so the same
# bookmarks Nyxt owns show up in Chromium as a read-only managed folder,
# with no manual HTML import. Nyxt stays the single writer; the mirror only
# reads the store.
#
# Why a mutable drop-in, not programs.chromium.extraOpts: extraOpts is
# store-static and would only refresh on rebuild. A service-written file
# refreshes at runtime. It is derived state — no preservation entry; boot
# regeneration covers the tmpfs root.
#
# Freshness: the service runs at boot AND on every store change (systemd
# path unit, PathChanged). Chromium caches policy at startup, so a new
# bookmark appears after a browser restart / chrome://policy reload, not
# instantly — the mirror is a reading surface, not a live view.
#
# Requires programs.chromium (it creates the managed-policy directory this
# service writes into). Root: writing /etc needs it; the single-user
# john:users default yields to that filesystem constraint. The service only
# reads john-owned data and writes one derived file.
{ self, ... }:
{
  flake.nixosModules.bookmarkMirror =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.bookmarkMirror;
      # shortcut: store path also lives in nyxt_bookmarks.py's LISP default
      # and syncthing-lead.nix's bookmarks folder — move all three together.
      store = "/var/lib/syncthing/bookmarks/bookmarks.lisp";
      out = "/etc/chromium/policies/managed/bookmarks.json";
      converter = self.packages.${pkgs.stdenv.hostPlatform.system}.nyxt-bookmarks;
    in
    {
      options.services.bookmarkMirror = {
        enable = lib.mkEnableOption "read-only Chromium mirror of the Nyxt bookmark store";
      };

      config = lib.mkIf cfg.enable {
        systemd.services.bookmark-mirror = {
          description = "Regenerate Chromium ManagedBookmarks policy from the Nyxt bookmark store";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            # Missing store (fresh share, sync conflict rename): skip and keep
            # the previous drop-in rather than overwrite it with an empty mirror.
            ConditionPathExists = store;
            ExecStart = "${converter}/bin/nyxt-bookmarks managed ${store} ${out}";
            ProtectSystem = "strict";
            ReadWritePaths = "/etc/chromium/policies/managed";
          };
        };

        systemd.paths.bookmark-mirror = {
          description = "Watch the Nyxt bookmark store for changes";
          wantedBy = [ "multi-user.target" ];
          pathConfig.PathChanged = store;
        };
      };
    };
}
