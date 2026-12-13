{ pkgs, ... }:

let
  version = "0.88.0";
  seccomp = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/nightly-labs/openbot/v${version}/docker/seccomp.json";
    hash = "sha256-ZlKJ5qHEEEX1UWbQsBmTySn3HfeOOjsmTzJSu44LPZ4=";
  };
in
{
  virtualisation.oci-containers = {
    backend = "docker";
    containers.openbot = {
      environment.OPENBOT_DISPLAY_SIZE = "1280x800";
      image = "ghcr.io/nightly-labs/openbot:${version}";
      volumes = [ "/var/lib/openbot/data:/data" ];
      extraOptions = [
        "--security-opt=seccomp=${seccomp}"
        "--security-opt=no-new-privileges:true"
        "--shm-size=1g"
        "--stop-timeout=60"
      ];
    };
  };

  # Back up a stopped copy, not live databases. Keep the desktop offline only
  # during the local copy, rather than the upload to B2.
  services.restic.backups.b2 = {
    paths = [ "/var/backup/openbot" ];
    backupPrepareCommand = ''
      set -eu
      # Refuse the tmpfs fallback if either persistent bind mount is missing.
      ${pkgs.util-linux}/bin/mountpoint -q /var/lib/openbot/data
      ${pkgs.util-linux}/bin/mountpoint -q /var/backup/openbot
      if ${pkgs.systemd}/bin/systemctl is-active --quiet docker-openbot.service; then
        touch /run/restic-backups-b2/openbot-was-active
        ${pkgs.systemd}/bin/systemctl stop docker-openbot.service
      fi
      ${pkgs.rsync}/bin/rsync -a --delete \
        /var/lib/openbot/data/ /var/backup/openbot/data/
      if test -f /run/restic-backups-b2/openbot-was-active; then
        ${pkgs.systemd}/bin/systemctl start docker-openbot.service
        rm /run/restic-backups-b2/openbot-was-active
      fi
    '';
    # NixOS runs this through ExecStopPost, including when preparation fails.
    backupCleanupCommand = ''
      set -eu
      if test -f /run/restic-backups-b2/openbot-was-active; then
        ${pkgs.systemd}/bin/systemctl start docker-openbot.service
        rm /run/restic-backups-b2/openbot-was-active
      fi
    '';
  };

  systemd.services.restic-backups-b2 = {
    # The shared Restic module already requires mounts for all backup paths.
    unitConfig.RequiresMountsFor = [ "/var/lib/openbot/data" ];
    # Cleanup may need to wait for the container's existing 120-second stop.
    serviceConfig.TimeoutStopSec = 180;
  };

  # Keep the database, sign-ins and encryption keyring together across reboots.
  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/openbot/data";
      user = "1000";
      group = "1000";
      mode = "0700";
    }
    {
      directory = "/var/backup/openbot";
      mode = "0700";
    }
  ];

  systemd.services.docker-openbot = {
    unitConfig.RequiresMountsFor = "/var/lib/openbot/data";
    serviceConfig.TimeoutStopSec = 120;
  };
}
