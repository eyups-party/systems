{ config, lib, ... }:

{
  config = lib.mkIf config.services.cliproxyapi.enable {
    sops.secrets = {
      "cliproxyapi/api-key".restartUnits = [ "cliproxyapi.service" ];
      "cliproxyapi/management-key".restartUnits = [ "cliproxyapi.service" ];
    };

    # Bind only to loopback; no reverse proxy or open firewall port.
    services.cliproxyapi.settings = {
      server.host = "127.0.0.1";
      observability.logs.logging-to-file = true;
      access.api-keys = [
        { _secret = config.sops.secrets."cliproxyapi/api-key".path; }
      ];
      management = {
        allow-remote = false;
        secret-key._secret = config.sops.secrets."cliproxyapi/management-key".path;
      };
    };

    # The root filesystem is tmpfs; persist OAuth tokens and management state.
    environment.persistence."/nix/persist".directories = [
      {
        directory = "/var/lib/cliproxyapi";
        user = "cliproxyapi";
        group = "cliproxyapi";
        mode = "0700";
      }
    ];
  };
}
