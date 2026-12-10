{
  imports = [
    ./hardware.nix
    ./networking.nix
    ./printing
    ./storage.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/persistence.nix
    ../../modules/nixos/secrets.nix

    ../../services/btrbk.nix
    ../../services/immich.nix
    ../../services/netbird/thinky.nix
    ../../services/nextcloud
    ../../services/postgresql.nix
    ../../services/restic.nix
    ../../services/traefik.nix
  ];

  networking.hostName = "thinky";

  # Collect unrooted builds without expiring system generations used for rollback.
  nix.gc = {
    automatic = true;
    dates = "Sun *-*-* 02:00:00";
    persistent = true;
  };

  system.stateVersion = "26.05";
}
