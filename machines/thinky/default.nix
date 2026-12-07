{
  imports = [
    ./hardware.nix
    ./netbird.nix
    ./networking.nix
    ./storage.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/persistence.nix
    ../../modules/nixos/secrets.nix

    ../../services/btrbk.nix
    ../../services/cups.nix
    ../../services/immich.nix
    ../../services/nextcloud.nix
    ../../services/postgresql.nix
    ../../services/restic.nix
    ../../services/traefik.nix
  ];

  networking.hostName = "thinky";

  system.stateVersion = "26.05";
}
