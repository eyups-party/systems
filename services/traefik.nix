{
  config,
  lib,
  vars,
  ...
}:

let
  inherit (config.services) immich nextcloud traefik;
  nextcloudPort = 8081;
in
{
  sops.secrets."traefik/cloudflare-dns-token".restartUnits = [ "traefik.service" ];

  services = {
    nginx.virtualHosts.${nextcloud.hostName}.listen = [
      {
        addr = "127.0.0.1";
        port = nextcloudPort;
      }
    ];

    traefik = {
      enable = true;
      staticConfigOptions = {
        global.aliasHeadersStrategy = "delete";
        entryPoints = {
          web = {
            address = ":80";
            http.redirections.entryPoint.to = "websecure";
          };
          websecure = {
            address = ":443";
            http3 = { };
            http.tls = {
              certResolver = "letsencrypt";
              domains = [ { main = "*.${vars.domains.lab}"; } ];
            };
            # Notify Push's self-test forwards a client IP through the loopback proxy.
            forwardedHeaders.trustedIPs = [
              "127.0.0.1"
              "::1"
            ];
            # Bound the request lifetime without cutting off large uploads after 60 seconds.
            transport.respondingTimeouts.readTimeout = "1h";
          };
        };

        certificatesResolvers.letsencrypt.acme = {
          inherit (vars.user) email;
          storage = "${traefik.dataDir}/acme.json";
          dnsChallenge = {
            provider = "cloudflare";
            resolvers = [ "1.1.1.1:53" ];
          };
        };
      };

      dynamicConfigOptions.http = {
        routers = {
          immich = {
            rule = "Host(`photos.${vars.domains.lab}`)";
            entryPoints = [ "websecure" ];
            service = "immich";
          };
          nextcloud = {
            rule = "Host(`${nextcloud.hostName}`)";
            entryPoints = [ "websecure" ];
            service = "nextcloud";
          };
        };
        services = {
          immich.loadBalancer.servers = [ { url = "http://${immich.host}:${toString immich.port}"; } ];
          nextcloud.loadBalancer.servers = [ { url = "http://127.0.0.1:${toString nextcloudPort}"; } ];
        };
      };
    };
  };

  systemd.services = {
    traefik = {
      unitConfig.RequiresMountsFor = traefik.dataDir;
      serviceConfig = {
        LoadCredential = "cloudflare-dns-token:${config.sops.secrets."traefik/cloudflare-dns-token".path}";
        Environment = "CLOUDFLARE_DNS_API_TOKEN_FILE=%d/cloudflare-dns-token";
      };
    };
    nextcloud-notify_push_setup = {
      after = [
        "nginx.service"
        "traefik.service"
      ];
      # Initial DNS-01 issuance can take longer than the setup unit's start-limit window.
      serviceConfig.RestartSec = lib.mkForce "30s";
    };
  };

  environment.persistence."/nix/persist".directories = [
    {
      directory = traefik.dataDir;
      user = "traefik";
      group = "traefik";
      mode = "0700";
    }
  ];
}
