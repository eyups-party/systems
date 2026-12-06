{
  config,
  lib,
  options,
  pkgs,
  vars,
  ...
}:

let
  hostName = "cloud.${vars.domains.lab}";
  dataDir = "/storage/nextcloud";
in
{
  sops.secrets = {
    "nextcloud/smtp-host" = { };
    "nextcloud/smtp-password" = { };
  };

  services = {
    nextcloud = {
      enable = true;
      package = pkgs.nextcloud35;
      phpPackage = pkgs.php85;
      inherit hostName;
      https = true;
      datadir = dataDir;
      # Joining the chunks of a multi-gigabyte upload outlasts the default two minutes.
      fastcgiTimeout = 3600;

      database.createLocally = true;
      config.dbtype = "pgsql";

      notify_push = {
        enable = true;
        # Reaches Nextcloud through the local Traefik and trusts loopback as a proxy,
        # so requests keep their client address.
        bendDomainToLocalhost = true;
      };

      extraApps = {
        inherit (config.services.nextcloud.package.packages.apps)
          calendar
          contacts
          mail
          notes
          tasks
          ;
      };

      secrets = {
        mail_smtphost = config.sops.secrets."nextcloud/smtp-host".path;
        mail_smtppassword = config.sops.secrets."nextcloud/smtp-password".path;
      };

      settings = {
        default_phone_region = "TR";
        # UTC: heavy background jobs run from 23:00 to 03:00 local time, before snapshots and backups.
        maintenance_window_start = 20;

        mail_smtpport = 465;
        mail_smtpsecure = "ssl";
        mail_smtpauth = true;
        mail_smtpname = "ops@${vars.domains.personal}";
        mail_from_address = "ops";
        mail_domain = vars.domains.personal;

        preview_ffmpeg_path = lib.getExe pkgs.ffmpeg-headless;
        enabledPreviewProviders =
          (options.services.nextcloud.settings.type.getSubOptions [ ]).enabledPreviewProviders.default
          ++ [
            "OC\\Preview\\HEIC"
            "OC\\Preview\\Movie"
          ];
      };
    };

    # Traefik terminates TLS; nginx only serves PHP on loopback.
    nginx.virtualHosts.${hostName}.listen = [
      {
        addr = "127.0.0.1";
        port = 8081;
      }
    ];

    restic.backups.b2 = {
      paths = [ dataDir ];
      # Unfinished chunked uploads; Nextcloud discards them after a day.
      exclude = [ "${dataDir}/data/*/uploads" ];
    };
  };

  systemd.services =
    lib.genAttrs
      [
        "nextcloud-setup"
        "nextcloud-update-db"
        "nextcloud-cron"
        "phpfpm-nextcloud"
      ]
      (_: {
        unitConfig.RequiresMountsFor = dataDir;
      });
}
