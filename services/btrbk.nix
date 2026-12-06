{
  services.btrbk.instances.storage = {
    onCalendar = "03:30";
    settings = {
      snapshot_dir = "/storage/snapshots";
      snapshot_preserve_min = "latest";
      snapshot_preserve = "7d 4w";
      subvolume = {
        "/storage/general" = { };
        "/storage/immich" = { };
        "/storage/nextcloud" = { };
      };
    };
  };

  # btrbk skips a source that is not a mounted Btrfs subvolume and reports the run as failed;
  # only the snapshot target has to be there for the others.
  systemd.services.btrbk-storage.unitConfig.RequiresMountsFor = "/storage/snapshots";
}
