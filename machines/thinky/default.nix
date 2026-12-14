{
  imports = [
    ./hardware.nix
    ./netbird.nix
    ./networking.nix
    ./printing
    ./storage.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/persistence.nix
    ../../modules/nixos/secrets.nix

    ../../services/btrbk.nix
    ../../services/cliproxyapi.nix
    ../../services/docker.nix
    ../../services/hindsight.nix
    ../../services/immich.nix
    ../../services/nextcloud
    ../../services/omp.nix
    ../../services/openbot.nix
    ../../services/postgresql.nix
    ../../services/restic.nix
    ../../services/traefik.nix
  ];

  services.cliproxyapi.enable = true;

  networking.hostName = "thinky";

  system.stateVersion = "26.05";
}
