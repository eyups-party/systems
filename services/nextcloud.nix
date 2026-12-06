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
  occ = lib.getExe config.services.nextcloud.occ;
  # Units calling occ run as Nextcloud does and load the credentials its configuration reads.
  occService = config.systemd.services.nextcloud-cron.serviceConfig;
in
{
  sops.secrets = {
    "nextcloud/smtp-host" = { };
    "nextcloud/smtp-password" = { };
    "nextcloud/oidc-client-secret" = { };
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
          user_oidc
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
      })
    // {
      nextcloud-app-settings = {
        description = "Nextcloud app settings kept in its database";
        wantedBy = [ "multi-user.target" ];
        requires = [ "nextcloud-setup.service" ];
        after = [ "nextcloud-setup.service" ];
        serviceConfig = {
          Type = "oneshot";
          inherit (occService) User;
          LoadCredential = occService.LoadCredential ++ [
            "oidc-client-secret:${config.sops.secrets."nextcloud/oidc-client-secret".path}"
          ];
        };
        script = ''
          ${occ} user_oidc:provider PocketID \
            --clientid=5d4d89a7-d83b-4c7e-ba40-ec6745c2665c \
            --clientsecret-file="$CREDENTIALS_DIRECTORY/oidc-client-secret" \
            --discoveryuri=https://id.${vars.domains.personal}/.well-known/openid-configuration
          # Pocket ID is the only way in, so the login page goes straight to it.
          ${occ} config:app:set user_oidc allow_multiple_user_backends --value=0
        '';
      };
    };
}
