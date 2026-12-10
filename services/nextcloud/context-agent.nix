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
  nextcloudUrl = "https://${nextcloud.hostName}";
  appId = "context_agent";
  appName = "Nextcloud Context Agent";
  daemon = "thinky-context-agent";
  port = "23001";
  version = "2.12.0";
  state = "/var/lib/nextcloud-context-agent";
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
  virtualisation.docker = {
    enable = true;
    # CLI/Compose support for development without granting root-equivalent group access.
    daemon.settings = {
      ip = "127.0.0.1";
      default-network-opts.bridge."com.docker.network.bridge.host_binding_ipv4" = "127.0.0.1";
    };
  };

  virtualisation.oci-containers = {
    backend = "docker";
    containers.nextcloud-context-agent = {
      image = "ghcr.io/nextcloud/context_agent@sha256:5717cec60b83ed533c62b882e46dd09757073ade1ae0c091db757a6659eb1d81";
      # Both ends use existing loopback listeners: no published port, proxy, or Docker socket in Nextcloud.
      networks = [ "host" ];
      user = "65534:65534";
      environment = {
        APP_HOST = "127.0.0.1";
        APP_ID = appId;
        APP_DISPLAY_NAME = appName;
        APP_PORT = port;
        APP_VERSION = version;
        APP_PERSISTENT_STORAGE = "/state";
        XDG_CACHE_HOME = "/tmp";
        NEXTCLOUD_URL = nextcloudUrl;
        PYTHONDONTWRITEBYTECODE = "1";
      };
      environmentFiles = [ "${state}/app.env" ];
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
  };

  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/docker";
      mode = "0710";
    }
    {
      directory = state;
      mode = "0700";
    }
  ];

  # The matching AppAPI registration is included in the existing Nextcloud PostgreSQL dump.
  services.restic.backups.b2.paths = [ state ];

  systemd.services = {
    docker.unitConfig.RequiresMountsFor = "/var/lib/docker";

    nextcloud-context-agent-secret = {
      description = "Initialize the persistent Context Agent state and credential";
      path = [ pkgs.openssl ];
      unitConfig.RequiresMountsFor = state;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        UMask = "0077";
      };
      script = ''
        install -d -o 65534 -g 65534 -m 0700 ${state}/data
        if [ ! -s ${state}/app.env ]; then
          tmp=$(mktemp ${state}/app.env.XXXXXXXX)
          trap 'rm -f -- "$tmp"' EXIT
          secret=$(openssl rand -hex 32)
          printf 'APP_SECRET=%s\n' "$secret" > "$tmp"
          mv -T -- "$tmp" ${state}/app.env
        fi
      '';
    };

    docker-nextcloud-context-agent = {
      requires = [ "nextcloud-context-agent-secret.service" ];
      after = [ "nextcloud-context-agent-secret.service" ];
    };

    nextcloud-context-agent-registration = {
      description = "Register the local Context Agent with Nextcloud AppAPI";
      wantedBy = [ "multi-user.target" ];
      requires = [ "docker-nextcloud-context-agent.service" ];
      after = [
        "docker-nextcloud-context-agent.service"
        "nextcloud-app-settings.service"
        "nextcloud-setup.service"
        "phpfpm-nextcloud.service"
        "traefik.service"
      ];
      unitConfig.RequiresMountsFor = [
        nextcloud.datadir
        state
      ];
      path = [ pkgs.curl ];
      serviceConfig = {
        inherit (occService) User;
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = "3min";
        UMask = "0077";
        RuntimeDirectory = "nextcloud-context-agent-registration";
        LoadCredential = occService.LoadCredential ++ [ "agent-env:${state}/app.env" ];
      };
      script = ''
        curl --fail --silent --show-error --retry 30 --retry-connrefused --retry-max-time 90 \
          --max-time 3 http://127.0.0.1:${port}/heartbeat >/dev/null
        ${occ} app:enable app_api
        apps=$(${occ} app_api:app:list --no-ansi)
        if grep -Fxq '${appId} (${appName}): ${version} [enabled]' <<< "$apps"; then
          exit 0
        fi
        if grep -q '^${appId} (' <<< "$apps"; then
          echo 'Existing Context Agent registration is disabled or has a different version; review before changing it.' >&2
          exit 1
        fi
        daemons=$(${occ} app_api:daemon:list --no-ansi)
        if ! grep -Fq '${daemon}' <<< "$daemons"; then
          ${occ} app_api:daemon:register ${daemon} '${appName}' manual-install http 127.0.0.1 ${nextcloudUrl}
        fi
        credential=$(< "$CREDENTIALS_DIRECTORY/agent-env")
        [[ $credential =~ ^APP_SECRET=([0-9a-f]{64})$ ]]
        secret=''${BASH_REMATCH[1]}
        info="$RUNTIME_DIRECTORY/info.xml"
        trap 'rm -f -- "$info"' EXIT
        # Put the shared secret in the private manifest, never in the command line.
        while IFS= read -r line; do
          if [[ $line == '</info>' ]]; then
            printf '<port>${port}</port><secret>%s</secret>\n' "$secret"
          fi
          printf '%s\n' "$line"
        done < ${manifest} > "$info"
        ${occ} app_api:app:register ${appId} ${daemon} --info-xml "$info" --wait-finish
        apps=$(${occ} app_api:app:list --no-ansi)
        grep -Fxq '${appId} (${appName}): ${version} [enabled]' <<< "$apps"
      '';
    };
  };
}
