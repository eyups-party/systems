{
  imports = [
    ./hardware.nix
    ./networking.nix
    ./storage.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/persistence.nix
    ../../modules/nixos/secrets.nix

    ../../services/btrbk.nix
    ../../services/immich.nix
    ../../services/nextcloud.nix
    ../../services/postgresql.nix
    ../../services/restic.nix
  ];

  networking.hostName = "thinky";

  services.restic.backups.b2.repository =
    "s3:https://s3.eu-central-003.backblazeb2.com/eyups-backups/thinky";

  system.stateVersion = "26.05";
}
