{
  config,
  lib,
  pkgs,
  ...
}:

let
  nextcloud = config.services.nextcloud;
  occ = lib.getExe nextcloud.occ;
  occService = config.systemd.services.nextcloud-cron.serviceConfig;
  url = "https://${nextcloud.hostName}";
  port = "23001";
  version = "2.12.0";
  persist = "/nix/persist";
  state = "/var/lib/nextcloud-context-agent";
  secret = "nextcloud/context-agent-secret";
  secretPlaceholder = config.sops.placeholder.${secret};
  manifest = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/nextcloud/context_agent/v${version}/appinfo/info.xml";
    hash = "sha256-u14zSM6aeiJQ9NQ+5o3f7n4/8x7rM7pNDiEEFAsw6z0=";
  };
in
{
  sops = {
    secrets.${secret} = { };
    templates = {
      "nextcloud-context-agent.env".content = "APP_SECRET=${secretPlaceholder}\n";
      "nextcloud-context-agent.xml".file = pkgs.runCommand "context-agent-info.xml" { } ''
        sed '/^<\/info>/i <port>${port}</port><secret>${secretPlaceholder}</secret>' ${manifest} > "$out"
      '';
    };
  };

  virtualisation.oci-containers.containers.nextcloud-context-agent = {
    image = "ghcr.io/nextcloud/context_agent@sha256:5717cec60b83ed533c62b882e46dd09757073ade1ae0c091db757a6659eb1d81";
    networks = [ "host" ];
    user = "65534:65534";
    environment = {
      APP_ID = "context_agent";
      APP_PORT = port;
      # AppAPI otherwise promotes its stored version on the first callback,
      # before OCC can update the registered routes and run initialization.
      APP_VERSION = "0";
      APP_PERSISTENT_STORAGE = "/state";
      XDG_CACHE_HOME = "/tmp";
      NEXTCLOUD_URL = url;
    };
    environmentFiles = [ config.sops.templates."nextcloud-context-agent.env".path ];
    volumes = [ "${state}/data:/state" ];
    tmpFs."/tmp" = [
      "mode=1777"
      "size=64m"
      "noexec"
      "nosuid"
      "nodev"
    ];
    extraOptions = [
      "--cap-drop=ALL"
      "--security-opt=no-new-privileges"
      "--read-only"
    ];
  };

  environment.persistence.${persist}.directories = [
    {
      directory = state;
      mode = "0700";
    }
  ];
  services.restic.backups.b2.paths = [ state ];

  systemd = {
    # Set ownership on disk even before the bind mount exists during activation.
    tmpfiles.settings.nextcloud-context-agent."${persist}${state}/data".d = {
      mode = "0700";
      user = "65534";
      group = "65534";
    };

    services = {
      docker-nextcloud-context-agent = {
        after = [
          "nextcloud-app-settings.service"
          "nginx.service"
          "phpfpm-nextcloud.service"
          "systemd-tmpfiles-resetup.service"
          "traefik.service"
        ];
        unitConfig.RequiresMountsFor = state;
        serviceConfig = {
          ExecStartPre = "${lib.getExe pkgs.curl} -fsS --max-time 3 --output /dev/null ${url}/status.php";
          RestartSec = "30s";
        };
      };

      nextcloud-context-agent-registration = {
        description = "Reconcile Context Agent with Nextcloud AppAPI";
        wantedBy = [ "docker-nextcloud-context-agent.service" ];
        requires = [ "docker-nextcloud-context-agent.service" ];
        after = [ "docker-nextcloud-context-agent.service" ];
        path = [
          pkgs.curl
          pkgs.jq
        ];
        serviceConfig = {
          inherit (occService) User;
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = "30s";
          TimeoutStartSec = "3min";
          LoadCredential = occService.LoadCredential ++ [
            "app-secret:${config.sops.secrets.${secret}.path}"
            "info.xml:${config.sops.templates."nextcloud-context-agent.xml".path}"
          ];
        };
        script = ''
          curl -fsS --retry 8 --retry-connrefused --retry-max-time 30 --max-time 3 \
            http://127.0.0.1:${port}/heartbeat >/dev/null
          ${occ} app:enable app_api
          apps=$(${occ} app_api:app:list --no-ansi)
          case "$apps" in
            *'context_agent (Nextcloud Context Agent): ${version} [enabled]'*) ;;
            *'context_agent (Nextcloud Context Agent): ${version} [disabled]'*)
              ${occ} app_api:app:enable context_agent
              ;;
            *'context_agent ('*)
              if ! timeout 90 ${occ} app_api:app:update context_agent --info-xml ${manifest} --wait-finish; then
                # AppAPI writes the version before init; a retry must not accept a partial update as enabled.
                ${occ} app_api:app:disable context_agent
                exit 1
              fi
              ;;
            *)
              daemons=$(${occ} app_api:daemon:list --no-ansi)
              if ! grep -qw thinky-context-agent <<< "$daemons"; then
                ${occ} app_api:daemon:register thinky-context-agent 'Nextcloud Context Agent' manual-install http 127.0.0.1 ${url}
              fi
              if ! timeout 90 ${occ} app_api:app:register context_agent thinky-context-agent --info-xml "$CREDENTIALS_DIRECTORY/info.xml" --wait-finish; then
                # Only undo the failed first registration; never remove existing app data.
                ${occ} app_api:app:unregister context_agent --silent --force
                exit 1
              fi
              ;;
          esac
          auth=$(printf ':%s' "$(< "$CREDENTIALS_DIRECTORY/app-secret")" | base64 -w0)
          printf 'AUTHORIZATION-APP-API: %s\n' "$auth" |
            curl -fsS --max-time 5 --header @- \
              -H 'OCS-APIRequest: true' -H 'EX-APP-ID: context_agent' -H 'EX-APP-VERSION: 0' \
              '${url}/ocs/v2.php/apps/app_api/ex-app/state?format=json' |
            jq -e '.ocs.data == 1' >/dev/null
        '';
      };
    };
  };
}
