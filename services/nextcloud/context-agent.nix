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
  state = "/var/lib/nextcloud-context-agent";
  secret = "nextcloud/context-agent-secret";
  release = pkgs.fetchurl {
    url = "https://github.com/nextcloud-releases/context_agent/releases/download/v${version}/context_agent-v${version}.tar.gz";
    hash = "sha256-k/Ve20K11TY5BB3+RiSFlm4T8q/7wJuXyp6SNh6+euQ=";
  };
  manifest =
    pkgs.runCommand "context-agent-${version}-info.xml" { nativeBuildInputs = [ pkgs.gnutar ]; }
      ''
        tar -xOf ${release} context_agent/appinfo/info.xml > "$out"
      '';
in
{
  sops.secrets.${secret} = { };
  sops.templates."nextcloud-context-agent.env".content = ''
    APP_SECRET=${config.sops.placeholder.${secret}}
  '';

  virtualisation.oci-containers.containers.nextcloud-context-agent = {
    image = "ghcr.io/nextcloud/context_agent@sha256:5717cec60b83ed533c62b882e46dd09757073ade1ae0c091db757a6659eb1d81";
    # No published ports or Docker socket in Nextcloud; both endpoints use loopback.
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
      PYTHONDONTWRITEBYTECODE = "1";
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

  environment.persistence."/nix/persist".directories = [
    {
      directory = state;
      mode = "0700";
    }
  ];
  services.restic.backups.b2.paths = [ state ];

  systemd = {
    tmpfiles.settings.nextcloud-context-agent."${state}/data".d = {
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
        # The Agent reads its enabled state only once, during startup.
        serviceConfig.ExecStartPre = "${lib.getExe pkgs.curl} -fsS --retry 5 --retry-connrefused --retry-max-time 15 --max-time 3 --output /dev/null ${url}/status.php";
      };

      nextcloud-context-agent-registration = {
        description = "Reconcile Context Agent with Nextcloud AppAPI";
        wantedBy = [ "multi-user.target" ];
        requires = [ "docker-nextcloud-context-agent.service" ];
        after = [ "docker-nextcloud-context-agent.service" ];
        path = [ pkgs.curl ];
        serviceConfig = {
          inherit (occService) User;
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = "30s";
          TimeoutStartSec = "3min";
          UMask = "0077";
          RuntimeDirectory = "nextcloud-context-agent-registration";
          LoadCredential = occService.LoadCredential ++ [
            "app-secret:${config.sops.secrets.${secret}.path}"
          ];
        };
        script = ''
          curl -fsS --retry 8 --retry-connrefused --retry-max-time 30 --max-time 3 \
            http://127.0.0.1:${port}/heartbeat >/dev/null
          ${occ} app:enable app_api
          apps=$(${occ} app_api:app:list --no-ansi)
          secret=$(< "$CREDENTIALS_DIRECTORY/app-secret")
          [[ $secret =~ ^[0-9a-f]{64}$ ]]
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
              info="$RUNTIME_DIRECTORY/info.xml"
              trap 'rm -f -- "$info"' EXIT
              { head -n -1 ${manifest}; printf '<port>${port}</port><secret>%s</secret>\n</info>\n' "$secret"; } > "$info"
              if ! timeout 90 ${occ} app_api:app:register context_agent thinky-context-agent --info-xml "$info" --wait-finish; then
                # Only undo the failed first registration; never remove existing app data.
                ${occ} app_api:app:unregister context_agent --silent --force
                exit 1
              fi
              ;;
          esac
          apps=$(${occ} app_api:app:list --no-ansi)
          grep -Fxq 'context_agent (Nextcloud Context Agent): ${version} [enabled]' <<< "$apps"
          # A healthy container and an enabled DB row do not prove the credentials match.
          auth=$(printf ':%s' "$secret" | base64 -w0)
          printf 'AUTHORIZATION-APP-API: %s\n' "$auth" |
            curl -fsS --max-time 5 --output /dev/null --header @- \
              -H 'OCS-APIRequest: true' -H 'EX-APP-ID: context_agent' -H 'EX-APP-VERSION: 0' \
              '${url}/ocs/v2.php/apps/app_api/ex-app/state?format=json'
        '';
      };
    };
  };
}
