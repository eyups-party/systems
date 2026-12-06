let
  subvolume = name: {
    device = "/dev/disk/by-uuid/df39960d-a417-4400-ba7c-7952f911faf6";
    fsType = "btrfs";
    options = [
      "subvol=${name}"
      "noatime"
      "compress=zstd:1"
      "nofail"
      "x-systemd.device-timeout=10s"
      # nofail drops the ordering before local-fs.target; tmpfiles rules must still reach the mounted volume.
      "x-systemd.before=systemd-tmpfiles-setup.service"
    ];
  };
in
{
  boot.initrd.luks.devices.thinky_storage = {
    device = "/dev/disk/by-uuid/629fa400-448d-42f7-99b3-2452147ea569";
    # A missing disk fails this entry after the wait; the boot continues without /storage.
    crypttabExtraOpts = [ "x-systemd.device-timeout=30s" ];
  };

  fileSystems = {
    "/" = {
      device = "none";
      fsType = "tmpfs";
      options = [
        "defaults"
        "size=4G"
        "mode=0755"
      ];
    };

    "/boot" = {
      device = "/dev/disk/by-label/NIXBOOT";
      fsType = "vfat";
      options = [
        "fmask=0022"
        "dmask=0022"
      ];
    };

    "/nix" = {
      device = "/dev/disk/by-label/NIX";
      fsType = "ext4";
    };

    "/storage/general" = subvolume "@general";
    "/storage/immich" = subvolume "@immich";
    "/storage/nextcloud" = subvolume "@nextcloud";
    "/storage/snapshots" = subvolume "@snapshots";
  };

  swapDevices = [
    {
      device = "/nix/persist/swapfile";
      size = 8192;
      priority = 1;
    }
  ];

  services = {
    btrfs.autoScrub = {
      enable = true;
      fileSystems = [ "/storage/general" ];
    };

    smartd = {
      enable = true;
      devices = [
        {
          device = "/dev/disk/by-id/ata-TOSHIBA_MQ01ABD100_48STP4TNT";
          options = "-d sat -d removable -a -o on -S on -s (S/../.././03|L/../../7/03) -W 4,45,50";
        }
      ];
    };

    fstrim.enable = true;

    restic.backups.b2.paths = [ "/storage/general" ];
  };
}
