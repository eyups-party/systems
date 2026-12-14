{ modulesPath, ... }:

{
  # The OCI image module defines the EFI partition and expands the ext4 root on boot.
  imports = [ (modulesPath + "/virtualisation/oci-image.nix") ];

  fileSystems."/boot".options = [ "umask=0077" ];
}
