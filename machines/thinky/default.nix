{
  imports = [
    ./hardware.nix
    ./networking.nix
    ./storage.nix

    ../../modules/nixos/base.nix
    ../../modules/nixos/persistence.nix
    ../../modules/nixos/secrets.nix
  ];

  networking.hostName = "thinky";

  system.stateVersion = "26.05";
}
