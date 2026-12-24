# Syncthing spoke — follows one hub (default: arariel, the fleet hub since
# migrate-services-arariel). Hub-and-spoke: this device only knows the hub;
# st, kp-vault and bookmarks are shared with it exclusively.
let
  userName = "john";
  groupName = "users";
  syncthingDir = "/var/lib/syncthing";
  syncthingConfigDir = "${syncthingDir}/config";
  st = "${syncthingDir}/st";
  kpVault = "${syncthingDir}/kp-vault";
  bookmarks = "${syncthingDir}/bookmarks";
in
{
  flake.nixosModules.syncthing-follow =
    { config, lib, ... }:
    let
      hub = config.services.syncthing-follow.hub;
    in
    {
      options.services.syncthing-follow.hub = {
        name = lib.mkOption {
          type = lib.types.str;
          default = "arariel";
          description = "Device name of the hub this spoke follows.";
        };
        id = lib.mkOption {
          type = lib.types.str;
          default = "5BCSHZR-F6MLD5B-CJECT3O-5QXUNF7-LO44FBK-JXKJ5HL-ZMFQ7OR-OUXW4AP";
          description = "Device ID of the hub (public key, not a secret).";
        };
      };

      config = {
        systemd.tmpfiles.rules = [
          "d ${syncthingDir} 0755 ${userName} ${groupName}"
          "d ${syncthingConfigDir} 0755 ${userName} ${groupName}"
          "d ${st} 0755 ${userName} ${groupName}"
          # 0700: keepass vault (usage side: keepass.nix). kp-vault, not
          # vault — ~/vault is the plaintext notes/writing tree.
          "d ${kpVault} 0700 ${userName} ${groupName}"
          "d ${bookmarks} 0755 ${userName} ${groupName}"
        ];

        services.syncthing = {
          enable = true;
          user = userName;
          # mkDefault: a host with an existing device identity pins its own
          # configDir — a new dir means a new device ID and a broken mesh.
          configDir = lib.mkDefault syncthingConfigDir;
          dataDir = syncthingDir;
          overrideDevices = true;
          overrideFolders = true;
          openDefaultPorts = true;
          settings = {
            devices.${hub.name}.id = hub.id;
            folders = {
              "st" = {
                path = st;
                devices = [ hub.name ];
              };
              # Keepass vault, spoke side — mirrors the hub declaration in
              # syncthing-lead.nix (path, versioning, peers).
              "kp-vault" = {
                path = kpVault;
                devices = [ hub.name ];
                versioning = {
                  type = "staggered";
                  params.maxAge = "31536000";
                };
              };
              # Bookmarks, spoke side — mirrors the hub declaration. Nyxt's
              # live bookmarks.lisp + Vanadium HTML exports; single writer
              # per file.
              "bookmarks" = {
                path = bookmarks;
                devices = [ hub.name ];
                versioning = {
                  type = "staggered";
                  params.maxAge = "31536000";
                };
              };
            };
          };
        };
      };
    };
}
