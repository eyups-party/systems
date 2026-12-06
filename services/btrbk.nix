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

  systemd.services.btrbk-storage.unitConfig.RequiresMountsFor = [
    "/storage/general"
    "/storage/immich"
    "/storage/nextcloud"
    "/storage/snapshots"
  ];
}
