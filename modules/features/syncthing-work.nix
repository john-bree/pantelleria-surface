# Syncthing on the work Mac — a spoke of the arariel hub, sharing exactly
# kp-vault + work-collab (NOT the st share). nix-darwin has no services.syncthing
# module, so this hand-rolls a launchd user agent + a declarative config.xml.
#
# Config model (verified against syncthing 2.1.7): given a config.xml, syncthing
# generates its identity (cert/key) on first run and keeps the declared peers +
# folders. The config.xml is seeded copy-if-absent, then syncthing owns it; the
# Mac's declared peers/folders never change, so it is never re-seeded. Enrolling
# the Mac's device ID happens on the HUB (syncthing-lead.nix), whose NixOS module
# re-applies its declarative config every activation. autoAcceptFolders=false
# keeps the Mac from picking up any other folder the hub offers (e.g. st).
#
# IMPERATIVE (enrollment, after the first Mac switch): read the Mac's device ID
# (`syncthing device-id`, config dir /var/lib/syncthing/config), then add it as
# the "work" device in syncthing-lead.nix and share kp-vault + work-collab with
# it; rebuild the hub. Until then the Mac runs but nothing syncs (two-phase).
#
# IMPERATIVE (hub re-point, migrate-services-arariel, one-time on the enrolled
# Mac): the config.xml seed is copy-if-absent, so a rebuild does NOT re-point
# an existing install (re-seeding would destroy the device identity). In the
# Mac's syncthing GUI (127.0.0.1:8384): add remote device arariel
# 5BCSHZR-F6MLD5B-CJECT3O-5QXUNF7-LO44FBK-JXKJ5HL-ZMFQ7OR-OUXW4AP, share
# kp-vault + work-collab with it, then remove the jehoel device. The seed
# below targets arariel for fresh installs.
_: {
  flake.darwinModules.syncthing-work =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    let
      user = config.system.primaryUser;
      syncthingDir = "/var/lib/syncthing";
      configDir = "${syncthingDir}/config";
      # Hub device ID — a public key, not a secret (same as syncthing-follow).
      arariel = "5BCSHZR-F6MLD5B-CJECT3O-5QXUNF7-LO44FBK-JXKJ5HL-ZMFQ7OR-OUXW4AP";
      folderXml = id: path: ''
        <folder id="${id}" label="${id}" path="${path}" type="sendreceive" rescanIntervalS="3600" fsWatcherEnabled="true" fsWatcherDelayS="10" ignorePerms="false" autoNormalize="true">
            <device id="${arariel}" introducedBy=""></device>
            <minDiskFree unit="%">1</minDiskFree>
            <versioning type="staggered"><param key="maxAge" val="31536000"></param></versioning>
            <copiers>0</copiers><pullerMaxPendingKiB>0</pullerMaxPendingKiB><hashers>0</hashers><order>random</order><ignoreDelete>false</ignoreDelete><scanProgressIntervalS>0</scanProgressIntervalS><pullerPauseS>0</pullerPauseS><maxConflicts>10</maxConflicts><disableSparseFiles>false</disableSparseFiles><disableTempIndexes>false</disableTempIndexes><paused>false</paused><weakHashThresholdPct>25</weakHashThresholdPct><markerName>.stfolder</markerName><copyOwnershipFromParent>false</copyOwnershipFromParent><modTimeWindowS>0</modTimeWindowS><maxConcurrentWrites>2</maxConcurrentWrites><disableFsync>false</disableFsync><blockPullOrder>standard</blockPullOrder><copyRangeMethod>standard</copyRangeMethod><caseSensitiveFS>false</caseSensitiveFS><junctionsAsDirs>false</junctionsAsDirs><syncOwnership>false</syncOwnership><sendOwnership>false</sendOwnership><syncXattrs>false</syncXattrs><sendXattrs>false</sendXattrs>
        </folder>'';
      configXml = pkgs.writeText "syncthing-work-config.xml" ''
        <configuration version="52">
            <device id="${arariel}" name="arariel" compression="metadata" introducer="false">
                <address>dynamic</address>
                <paused>false</paused>
                <autoAcceptFolders>false</autoAcceptFolders>
            </device>
        ${folderXml "kp-vault" "${syncthingDir}/kp-vault"}
        ${folderXml "work-collab" "${syncthingDir}/work-collab"}
            <gui enabled="true" tls="false"><address>127.0.0.1:8384</address></gui>
        </configuration>
      '';
    in
    {
      environment.systemPackages = [ pkgs.syncthing ];

      # kp-vault dir comes from the keepass module; create the rest. config dir
      # is 0700 (holds the private key). Absolute paths — activation PATH is not
      # guaranteed.
      # nix-darwin only runs its built-in activation scripts; a custom name is
      # silently skipped. extraActivation runs before userLaunchd, so the config
      # is seeded before the syncthing agent starts.
      system.activationScripts.extraActivation.text = lib.mkAfter ''
        /usr/bin/install -d -m 0755 -o ${user} -g "$(/usr/bin/id -gn ${user})" ${syncthingDir}
        /usr/bin/install -d -m 0700 -o ${user} -g "$(/usr/bin/id -gn ${user})" ${configDir}
        /usr/bin/install -d -m 0755 -o ${user} -g "$(/usr/bin/id -gn ${user})" ${syncthingDir}/work-collab
        if [ ! -e ${configDir}/config.xml ]; then
          /usr/bin/install -m 0600 -o ${user} -g "$(/usr/bin/id -gn ${user})" \
            ${configXml} ${configDir}/config.xml
        fi
      '';

      launchd.user.agents.syncthing = {
        command = "${pkgs.syncthing}/bin/syncthing serve --config ${configDir} --data ${syncthingDir} --no-browser";
        serviceConfig = {
          KeepAlive = true;
          RunAtLoad = true;
          ProcessType = "Background";
          StandardOutPath = "${syncthingDir}/syncthing.log";
          StandardErrorPath = "${syncthingDir}/syncthing.log";
        };
      };
    };
}
