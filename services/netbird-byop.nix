{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.netbird-byop;
  stateDir = "/var/lib/netbird-byop";
in
{
  options.services.netbird-byop = {
    enable = lib.mkEnableOption "a NetBird Cloud account-scoped reverse proxy";

    domain = lib.mkOption {
      type = lib.types.nonEmptyStr;
      description = "Public apex domain of the NetBird account cluster.";
    };

    listenIP = lib.mkOption {
      type = lib.types.strMatching "([0-9]{1,3}\\.){3}[0-9]{1,3}";
      description = "Dedicated local IPv4 address for the public TCP 443 listener, reachable directly or by TLS passthrough.";
    };

    tokenFile = lib.mkOption {
      type = lib.types.strMatching "/run/.+";
      description = "Root-managed runtime file containing the raw account-scoped BYOP token.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.listenIP != "0.0.0.0";
        message = "NetBird BYOP needs a dedicated listen IP, not a wildcard bind.";
      }
    ];

    systemd.services.netbird-byop = {
      description = "NetBird Cloud account reverse proxy";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      environment = {
        HOME = stateDir;
        NB_PROXY_DOMAIN = cfg.domain;
        NB_PROXY_ADDRESS = "${cfg.listenIP}:443";
        NB_PROXY_CERTIFICATE_DIRECTORY = "${stateDir}/certs";
        NB_PROXY_ACME_CERTIFICATES = "true";
        NB_PROXY_HEALTH_ADDRESS = "127.0.0.1:18080";
        # HTTP/HTTPS pilot only: do not create L4 mappings. This flag only disables custom port selection.
        # L4 mappings can still create wildcard listeners. Check V1's TCP 443 bind before enabling BYOP.
        NB_PROXY_SUPPORTS_CUSTOM_PORTS = "false";
        NB_PROXY_REQUIRE_SUBDOMAIN = "true";
        NB_PROXY_GEO_DATA_DIR = "";
      };

      script = ''
        NB_PROXY_TOKEN=$(<"$CREDENTIALS_DIRECTORY/proxy-token")
        export NB_PROXY_TOKEN
        exec ${lib.getExe pkgs.netbird-proxy}
      '';

      serviceConfig = {
        DynamicUser = true;
        StateDirectory = "netbird-byop";
        StateDirectoryMode = "0700";
        LoadCredential = "proxy-token:${cfg.tokenFile}";
        AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
        CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
        ProtectHome = true;
        PrivateTmp = true;
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };
  };
}
