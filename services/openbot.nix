{
  config,
  pkgs,
  vars,
  ...
}:

let
  version = "0.89.0";
  gateway = "172.30.42.1";
  address = "172.30.42.2";
  seccomp = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/nightly-labs/openbot/v${version}/docker/seccomp.json";
    hash = "sha256-ZlKJ5qHEEEX1UWbQsBmTySn3HfeOOjsmTzJSu44LPZ4=";
  };
  # Reached with `ssh -F /run/omp-ssh/config thinky omp acp` as OpenBot's custom ACP agent.
  sshConfig = pkgs.writeText "openbot-omp-ssh-config" ''
    Host thinky
      HostName ${gateway}
      User omp
      IdentityFile /run/omp-ssh/key
      UserKnownHostsFile /run/omp-ssh/known_hosts
      StrictHostKeyChecking yes
      ServerAliveInterval 30
  '';
  knownHosts = pkgs.writeText "openbot-omp-known_hosts" ''
    ${gateway} ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIF7QryJ7Atmr2gcHxlUaY7DUYQOx5lqAwwI2hjQRjSF
  '';
in
{
  virtualisation.oci-containers = {
    backend = "docker";
    containers.openbot = {
      environment.OPENBOT_DISPLAY_SIZE = "1280x800";
      image = "ghcr.io/nightly-labs/openbot:${version}";
      volumes = [
        "/var/lib/openbot/data:/data"
        "${sshConfig}:/run/omp-ssh/config:ro"
        "${knownHosts}:/run/omp-ssh/known_hosts:ro"
        "${config.sops.secrets."openbot/omp-key".path}:/run/omp-ssh/key:ro"
      ];
      networks = [ "openbot" ];
      extraOptions = [
        "--ip=${address}"
        "--add-host=cliproxy.${vars.domains.lab}:${gateway}"
        "--security-opt=seccomp=${seccomp}"
        "--security-opt=no-new-privileges:true"
        "--shm-size=1g"
        "--stop-timeout=60"
      ];
    };
  };

  networking.firewall.extraInputRules = ''
    iifname "br-openbot" ip saddr ${address} ip daddr ${gateway} tcp dport 443 accept
  '';
  services.traefik.dynamicConfigOptions.http.middlewares.cliproxy-lan.ipAllowList.sourceRange = [
    "${address}/32"
  ];

  # Readable by the container user, so any OpenBot agent can log in as omp; only from the container address.
  sops.secrets."openbot/omp-key" = {
    uid = 1000;
    gid = 1000;
    restartUnits = [ "docker-openbot.service" ];
  };
  users.users.omp.openssh.authorizedKeys.keys = [
    "from=\"${address}\" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIC6PuYgCZtNhOwYPRmauDObeOn0Nala+JJsUiyMtEy4F openbot"
  ];

  # Back up a stopped copy, not live databases. Keep the desktop offline only
  # during the local copy, rather than the upload to B2.
  services.restic.backups.b2 = {
    paths = [ "/var/backup/openbot" ];
    backupPrepareCommand = ''
      set -eu
      # Refuse the tmpfs fallback if either persistent bind mount is missing.
      ${pkgs.util-linux}/bin/mountpoint -q /var/lib/openbot/data
      ${pkgs.util-linux}/bin/mountpoint -q /var/backup/openbot
      if ${pkgs.systemd}/bin/systemctl is-active --quiet docker-openbot.service; then
        touch /run/restic-backups-b2/openbot-was-active
        ${pkgs.systemd}/bin/systemctl stop docker-openbot.service
      fi
      ${pkgs.rsync}/bin/rsync -a --delete \
        /var/lib/openbot/data/ /var/backup/openbot/data/
      if test -f /run/restic-backups-b2/openbot-was-active; then
        ${pkgs.systemd}/bin/systemctl start docker-openbot.service
        rm /run/restic-backups-b2/openbot-was-active
      fi
    '';
    # NixOS runs this through ExecStopPost, including when preparation fails.
    backupCleanupCommand = ''
      set -eu
      if test -f /run/restic-backups-b2/openbot-was-active; then
        ${pkgs.systemd}/bin/systemctl start docker-openbot.service
        rm /run/restic-backups-b2/openbot-was-active
      fi
    '';
  };

  systemd.services.restic-backups-b2 = {
    # The shared Restic module already requires mounts for all backup paths.
    unitConfig.RequiresMountsFor = [ "/var/lib/openbot/data" ];
    # Cleanup may need to wait for the container's existing 120-second stop.
    serviceConfig.TimeoutStopSec = 180;
  };

  # Keep the database, sign-ins and encryption keyring together across reboots.
  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/openbot/data";
      user = "1000";
      group = "1000";
      mode = "0700";
    }
    {
      directory = "/var/backup/openbot";
      mode = "0700";
    }
  ];

  systemd.services.docker-openbot = {
    preStart = ''
      if ! docker network inspect openbot >/dev/null 2>&1; then
        docker network create --subnet=172.30.42.0/29 --gateway=${gateway} \
          --opt=com.docker.network.bridge.name=br-openbot openbot
      fi
    '';
    unitConfig.RequiresMountsFor = "/var/lib/openbot/data";
    serviceConfig.TimeoutStopSec = 120;
  };
}
