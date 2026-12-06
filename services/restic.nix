{ config, ... }:

let
  inherit (config.services.restic.backups) b2;
in
{
  sops.secrets = {
    "restic/repository" = { };
    "restic/password" = { };
    "restic/environment" = { };
  };

  services.restic.backups = {
    b2 = {
      repositoryFile = config.sops.secrets."restic/repository".path;
      passwordFile = config.sops.secrets."restic/password".path;
      environmentFile = config.sops.secrets."restic/environment".path;
      timerConfig = {
        OnCalendar = "04:00";
        RandomizedDelaySec = "1h";
        Persistent = true;
      };
      checkOpts = [ "--with-cache" ];
    };

    # Reads a random 40 GiB sample of the stored data every month.
    b2-verify = {
      inherit (b2) repositoryFile passwordFile environmentFile;
      timerConfig = {
        OnCalendar = "*-*-15 13:00";
        Persistent = true;
      };
      checkOpts = [ "--read-data-subset=40G" ];
    };
  };

  # A missing mount fails the backup before an empty directory can reach the retention policy.
  systemd.services.restic-backups-b2.unitConfig.RequiresMountsFor = b2.paths;

  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/cache/restic-backups-b2";
      mode = "0700";
    }
  ];
}
