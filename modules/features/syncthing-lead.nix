# Syncthing lead node (jehoel). Device IDs are public identifiers — not secrets.
# GUI auth is OFF: the syncthing docs' condition for an authless GUI is
# that it not be reachable from untrusted networks — the vhost below
# allows only tailnet + LAN sources, and no public DNS record exists
# (the name resolves on the tailnet via split-DNS only).
let
  baseDomain = "otwell.dev";
  syncthingPort = 8384;
in
_: {
  flake.nixosModules.syncthing-lead = _: {
    services = {
      # Tailnet-only + LAN: no public record (ddclient list); nginx
      # refuses every other source outright. Empty GUI user = auth
      # disabled server-side (syncthing ignores the password then;
      # "" also clears the stored bcrypt hash via the config PATCH).
      nginx.virtualHosts."syncthing.${baseDomain}" = {
        forceSSL = true;
        useACMEHost = "otwell.dev";
        locations."/".proxyPass = "http://localhost:${toString syncthingPort}";
        locations."/".extraConfig = ''
          allow 100.64.0.0/10; # Tailscale CGNAT
          allow 192.168.0.0/16; # home LAN (192.168.50.0/24 today)
          allow 10.0.0.0/8; # LAN renumbering headroom
          deny all;
        '';
      };

      syncthing = {
        enable = true;
        user = "john";
        overrideDevices = true;
        overrideFolders = true;
        openDefaultPorts = true;
        settings = {
          # Corporate spokes (work Mac, ZScaler) only pass outbound 443, so
          # the hub must sit on a 443 relay: a dynamic pool join lands on a
          # random port (22067 etc.) the Mac cannot dial, and direct 22000
          # is blocked too. Pinned community relays, two for redundancy.
          # shortcut: community relays can vanish from the pool, run our own
          # strelaysrv (443 via nginx ALPN routing) if these pins die.
          options.listenAddresses = [
            "tcp://0.0.0.0:22000"
            "quic://0.0.0.0:22000"
            "relay://80.99.1.25:443/?id=ID5EIWP-UYD4ZNG-HOZLKV7-DBG5TSR-2UPUEB3-TSFRYMT-2UAURKW-PN3FUQZ"
            "relay://31.70.111.17:443/?id=UUFZSVU-BHYTDPY-ROWAMKY-VH6B7IO-7YEEAII-DG6L6UH-XL3XHGV-IPPECA4"
          ];
          devices = {
            # Device IDs are public keys — not secrets.
            # IMPERATIVE (hub re-point, migrate-services-arariel): on each
            # phone (uriel/pixel8, Syncthing-Fork) add arariel as a remote
            # device (ID below), share its folders with arariel, verify
            # completion, then remove the jehoel device. jehoel's demotion
            # to follow waits for every spoke to move.
            # Hub-and-spoke: spokes (pixel8, pixel9, raphael) only know
            # jehoel; folders are shared with registered peers, and peers
            # are not introducers, so they never sync with each other.
            # TODO(raphael): get raphael's syncthing device ID
            # (`syncthing --device-id` or GUI: Actions > Show ID), then
            # uncomment + add "raphael" to the st devices, the vault
            # peers list in keepass.nix, and the bookmarks folder:
            # "raphael".id = "XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX";
            "pixel8".id = "7YWROAI-Z66BW2L-UE2DPVL-WOEMEBH-FNRKHPQ-NVDXRHR-EQOXICC-CDRLLAF";
            # uriel (Pixel 9 Pro) — new device ID after the factory reset
            "uriel".id = "NJJT572-SPO5KTH-75G7R6L-OVXIL4O-FLOKRYV-CKBOP7R-2AB7UDV-CGYT6AM";
            # work (company MacBook) — kp-vault + work-collab only, NOT st.
            "work".id = "CQ5N5JS-X3UCI6C-ONHNGYD-TD45DOJ-MHNWAC5-BXVVJHZ-XQPDSGP-CS3IZQO";
            # Migration overlap (migrate-services-arariel): the two hubs
            # declare each other so every folder replicates jehoel→arariel
            # before the spokes re-point. jehoel's entry is inert on jehoel
            # itself (syncthing ignores its own ID as a peer).
            "jehoel".id = "HHZ2ZME-NTVYDQC-2MVT6VX-6KIKWI4-F3R2KDS-OM6WCKT-W4TDXUX-Y6ERQQI";
            "arariel".id = "5BCSHZR-F6MLD5B-CJECT3O-5QXUNF7-LO44FBK-JXKJ5HL-ZMFQ7OR-OUXW4AP";
          };
          folders = {
            "st" = {
              path = "/var/lib/syncthing/st";
              devices = [
                "pixel8"
                "uriel"
                "jehoel"
                "arariel"
              ];
            };

            # Keepass vault — dedicated folder, NOT inside st: small
            # sync surface, and the phone subscribes to ONLY this
            # folder. Named kp-vault, not vault, to avoid confusion
            # with ~/vault (plaintext notes/writing).
            # Usage discipline (merge-on-conflict, single-writer,
            # key-file-out-of-band) documented in keepass.nix.
            # TODO(raphael): add "raphael" to devices once its ID lands
            # (see devices TODO above) — and it arrives automatically on
            # raphael via syncthing-follow.
            "kp-vault" = {
              path = "/var/lib/syncthing/kp-vault";
              devices = [
                "uriel"
                "work"
                "jehoel"
                "arariel"
              ];
              # Staggered versioning = the KeePassXC-recommended sync
              # safety net (old versions on a decaying schedule:
              # ~per-minute recent, thinning to per-week old; maxAge
              # 365d). Recovers from bad overwrites/deletions that sync
              # would otherwise propagate everywhere.
              versioning = {
                type = "staggered";
                params.maxAge = "31536000";
              };
            };

            # Bookmarks — Nyxt's LIVE bookmarks.lisp (single writer:
            # Nyxt on jehoel, pointed here via nyxt/config.lisp) plus
            # Chrome/Vanadium HTML exports for phone import
            # (nyxt-bookmarks CLI, packaged in nyxt.nix). Each file has exactly one
            # writer, so no conflict surface. Staggered versioning as
            # the usual safety net.
            "bookmarks" = {
              path = "/var/lib/syncthing/bookmarks";
              devices = [
                "uriel"
                "jehoel"
                "arariel"
                # TODO(raphael): add "raphael" here once its device ID
                # lands (see devices TODO above); follow side is already
                # declared in syncthing-follow.nix.
              ];
              versioning = {
                type = "staggered";
                params.maxAge = "31536000";
              };
            };

            # Work collaboration — ONLY between jehoel and the work Mac (a
            # deliberate, scoped share; see OKF work-syncthing). Staggered
            # versioning as a safety net, like kp-vault.
            "work-collab" = {
              path = "/var/lib/syncthing/work-collab";
              devices = [
                "work"
                "jehoel"
                "arariel"
              ];
              versioning = {
                type = "staggered";
                params.maxAge = "31536000";
              };
            };

            # SilverBullet space — dual-homed jehoel↔arariel (design D1):
            # agents edit on jehoel, the web service serves on arariel.
            # Plain markdown; conflicts are diffable copies. Staggered
            # versioning as the kp-vault-style safety net.
            "sb" = {
              path = "/home/john/vault/sb";
              devices = [
                "jehoel"
                "arariel"
              ];
              versioning = {
                type = "staggered";
                params.maxAge = "31536000";
              };
            };
          };
          gui = {
            # Auth off (see header): empty user disables the GUI login;
            # password "" clears the stored hash via the module's
            # config PATCH. Access gate is the nginx allow list above.
            user = "";
            password = "";
            insecureSkipHostcheck = true;
          };
        };
      };
    };

    systemd = {
      tmpfiles.rules = [
        "d /var/lib/syncthing 0755 john users"
        "d /var/lib/syncthing/st 0755 john users"
        # 0700: keepass vault — only john (syncthing + KeePassXC run as
        # john) needs access. Usage side: keepass.nix.
        "d /var/lib/syncthing/kp-vault 0700 john users"
        "d /var/lib/syncthing/bookmarks 0755 john users"
        "d /var/lib/syncthing/work-collab 0755 john users"
        # sb space: git metadata is single-writer on jehoel — syncing .git
        # races locks/objects. (?d) lets deletions of ignored files through.
        "d /home/john/vault/sb 0755 john users"
        "f /home/john/vault/sb/.stignore 0644 john users - (?d).git"
      ];
    };
  };
}
