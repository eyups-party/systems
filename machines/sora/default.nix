{
  imports = [
    ./hardware.nix
    ./storage.nix

    ../../modules/nixos/base.nix
  ];

  networking.hostName = "sora";

  # The base module provisions the admin key from vars.nix.
  systemd.services.fetch-ssh-keys.enable = false;
  security.sudo.wheelNeedsPassword = false;

  system.stateVersion = "26.11";
}
