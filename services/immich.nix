{ config, vars, ... }:

let
  renderDevice = "/dev/dri/renderD128";
in
{
  # Immich reads these into its configuration when the server starts.
  sops.secrets = {
    "immich/oauth-client-id".restartUnits = [ "immich-server.service" ];
    "immich/oauth-client-secret".restartUnits = [ "immich-server.service" ];
  };

  services.immich = {
    enable = true;
    host = "127.0.0.1";
    mediaLocation = "/storage/immich";
    accelerationDevices = [ renderDevice ];
    settings = {
      server.externalDomain = "https://photos.${vars.domains.lab}";

      ffmpeg = {
        accel = "vaapi";
        accelDecode = true;
        preferredHwDevice = renderDevice;
      };

      oauth = {
        enabled = true;
        issuerUrl = "https://id.${vars.domains.personal}";
        clientId._secret = config.sops.secrets."immich/oauth-client-id".path;
        clientSecret._secret = config.sops.secrets."immich/oauth-client-secret".path;
        scope = "openid email profile";
        buttonText = "Login with Pocket ID";
        autoRegister = false;
        mobileOverrideEnabled = false;
      };

      passwordLogin.enabled = false;
    };
  };

  systemd.services.immich-server.unitConfig.RequiresMountsFor = "/storage/immich";

  # Thumbnails and transcodes are regenerated from the originals and stay out of the backup.
  services.restic.backups.b2.paths = [
    "/storage/immich/backups"
    "/storage/immich/library"
    "/storage/immich/profile"
    "/storage/immich/upload"
  ];

  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/cache/immich";
      user = "immich";
      group = "immich";
    }
  ];
}
