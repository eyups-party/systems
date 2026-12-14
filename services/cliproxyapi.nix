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
      # Hide superseded models; image models and the current generation stay listed.
      oauth.excluded-models = {
        claude = [
          "claude-3-*"
          "claude-opus-4*"
          "claude-sonnet-4*"
          "claude-haiku-4*"
          "claude-opus-5"
          "claude-sonnet-5"
          "claude-fable-5"
          "claude-fable-5-1"
        ];
        codex = [
          "gpt-5*"
          "gpt-6-astra"
          "gpt-6-sol"
          "gpt-6.1-sol"
          "gpt-6.2-astra"
        ];
      };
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
