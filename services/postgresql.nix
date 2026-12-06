{ pkgs, ... }:

{
  services = {
    postgresql = {
      enable = true;
      package = pkgs.postgresql_18;
    };

    postgresqlBackup = {
      enable = true;
      startAt = [ ];
    };

    restic.backups.b2.paths = [ "/var/backup/postgresql" ];
  };

  # Every backup starts with a fresh dump and does not run when the dump fails.
  systemd.services.restic-backups-b2 = {
    requires = [ "postgresqlBackup.service" ];
    after = [ "postgresqlBackup.service" ];
  };

  environment.persistence."/nix/persist".directories = [
    "/var/lib/postgresql"
    "/var/backup/postgresql"
  ];
}
