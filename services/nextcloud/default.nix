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
  imports = [ ./context-agent.nix ];

  sops.secrets = {
    # PHP-FPM copies its credentials when it starts.
    "nextcloud/smtp-host".restartUnits = [ "phpfpm-nextcloud.service" ];
    "nextcloud/smtp-username".restartUnits = [ "phpfpm-nextcloud.service" ];
    "nextcloud/smtp-password".restartUnits = [ "phpfpm-nextcloud.service" ];
    "nextcloud/smtp-from-address".restartUnits = [ "phpfpm-nextcloud.service" ];
    "nextcloud/smtp-from-domain".restartUnits = [ "phpfpm-nextcloud.service" ];

    # These reach Nextcloud only when the settings unit writes them into its database.
    "nextcloud/oidc-client-id".restartUnits = [ "nextcloud-app-settings.service" ];
    "nextcloud/oidc-client-secret".restartUnits = [ "nextcloud-app-settings.service" ];
    "nextcloud/openrouter-api-key".restartUnits = [ "nextcloud-app-settings.service" ];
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
          integration_openai
          mail
          notes
          tasks
          user_oidc
          ;

        # Not in nixpkgs yet.
        assistant = pkgs.fetchNextcloudApp rec {
          appName = "assistant";
          appVersion = "4.2.0";
          url = "https://github.com/nextcloud-releases/assistant/releases/download/v${appVersion}/assistant-v${appVersion}.tar.gz";
          hash = "sha256-8ZhWEvPX9tABdv/ECq8FgkyK5YTHJG1GCncdwYD+3f4=";
          license = "agpl3Plus";
        };
      };

      secrets = {
        mail_smtphost = config.sops.secrets."nextcloud/smtp-host".path;
        mail_smtpname = config.sops.secrets."nextcloud/smtp-username".path;
        mail_smtppassword = config.sops.secrets."nextcloud/smtp-password".path;
        mail_from_address = config.sops.secrets."nextcloud/smtp-from-address".path;
        mail_domain = config.sops.secrets."nextcloud/smtp-from-domain".path;
      };

      settings = {
        default_phone_region = "TR";
        # UTC: heavy background jobs run from 23:00 to 03:00 local time, before snapshots and backups.
        maintenance_window_start = 20;

        mail_smtpport = 465;
        mail_smtpsecure = "ssl";
        mail_smtpauth = true;

        preview_ffmpeg_path = lib.getExe pkgs.ffmpeg-headless;
        enabledPreviewProviders =
          (options.services.nextcloud.settings.type.getSubOptions [ ]).enabledPreviewProviders.default
          ++ [
            "OC\\Preview\\HEIC"
            "OC\\Preview\\Movie"
          ];
      };
    };

    # Traefik terminates TLS; nginx only serves Nextcloud on loopback.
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
      nextcloud-notify_push_setup = {
        after = [
          "nginx.service"
          "traefik.service"
        ];
        # Initial DNS-01 issuance can take longer than the setup unit's start-limit window.
        serviceConfig.RestartSec = lib.mkForce "30s";
      };

      nextcloud-app-settings = {
        description = "Nextcloud app settings kept in its database";
        wantedBy = [ "multi-user.target" ];
        # Ordered only: requiring the setup oneshot would run it again whenever this unit or the worker starts.
        after = [ "nextcloud-setup.service" ];
        unitConfig.RequiresMountsFor = dataDir;
        serviceConfig = {
          Type = "oneshot";
          # Stays active, so only a changed unit or secret runs it again.
          RemainAfterExit = true;
          inherit (occService) User;
          LoadCredential = occService.LoadCredential ++ [
            "oidc-client-id:${config.sops.secrets."nextcloud/oidc-client-id".path}"
            "oidc-client-secret:${config.sops.secrets."nextcloud/oidc-client-secret".path}"
            "openrouter-api-key:${config.sops.secrets."nextcloud/openrouter-api-key".path}"
          ];
        };
        script = ''
          ${occ} user_oidc:provider PocketID \
            --clientid="$(< "$CREDENTIALS_DIRECTORY/oidc-client-id")" \
            --clientsecret-file="$CREDENTIALS_DIRECTORY/oidc-client-secret" \
            --discoveryuri=https://id.${vars.domains.personal}/.well-known/openid-configuration
          # Pocket ID is the only way in, so the login page goes straight to it.
          ${occ} config:app:set user_oidc allow_multiple_user_backends --type=string --value=0

          ${occ} config:app:set integration_openai url --type=string \
            --value=https://openrouter.ai/api/v1
          ${occ} config:app:set integration_openai api_key --type=string --lazy --sensitive \
            --value="$(< "$CREDENTIALS_DIRECTORY/openrouter-api-key")"
          ${occ} config:app:set integration_openai default_completion_model_id --type=string --lazy \
            --value=openai/gpt-6-luna
        '';
      };

      nextcloud-ai-worker = {
        description = "Nextcloud AI task worker";
        wantedBy = [ "multi-user.target" ];
        requires = [ "nextcloud-app-settings.service" ];
        after = [ "nextcloud-app-settings.service" ];
        serviceConfig = {
          inherit (occService) User LoadCredential;
          # Runs Assistant requests as they arrive instead of on the next cron pass,
          # and exits on this interval to pick up changed settings.
          ExecStart = "${occ} taskprocessing:worker --timeout=300";
          Restart = "always";
          # Slower than the start limit can count, so a failing worker retries at this pace instead of spinning.
          RestartSec = 10;
        };
      };
    };
}
