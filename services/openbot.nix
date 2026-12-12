{ pkgs, ... }:

let
  version = "0.88.0";
  seccomp = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/nightly-labs/openbot/v${version}/docker/seccomp.json";
    hash = "sha256-ZlKJ5qHEEEX1UWbQsBmTySn3HfeOOjsmTzJSu44LPZ4=";
  };
in
{
  virtualisation.oci-containers = {
    backend = "docker";
    containers.openbot = {
      image = "ghcr.io/nightly-labs/openbot:${version}";
      volumes = [ "/var/lib/openbot/data:/data" ];
      extraOptions = [
        "--security-opt=seccomp=${seccomp}"
        "--security-opt=no-new-privileges:true"
        "--shm-size=1g"
        "--stop-timeout=60"
      ];
    };
  };

  # Keep the database, sign-ins and encryption keyring together across reboots.
  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/openbot/data";
      user = "1000";
      group = "1000";
      mode = "0700";
    }
  ];

  systemd.services.docker-openbot = {
    unitConfig.RequiresMountsFor = "/var/lib/openbot/data";
    serviceConfig.TimeoutStopSec = 120;
  };
}
