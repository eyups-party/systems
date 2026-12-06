{
  config,
  vars,
  ...
}:

let
  inherit (config.services) immich nextcloud traefik;
in
{
  sops.secrets."traefik/cloudflare-dns-token".restartUnits = [ "traefik.service" ];

  services.traefik = {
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
          asDefault = true;
          http3 = { };
          http.tls = {
            certResolver = "letsencrypt";
            domains = [ { main = "*.${vars.domains.lab}"; } ];
          };
          # Preserve the client IP in the Notify Push loopback self-test.
          forwardedHeaders.trustedIPs = [
            "127.0.0.1"
            "::1"
          ];
          # Allow large uploads without disabling read deadlines.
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
          service = "immich";
        };
        nextcloud = {
          rule = "Host(`${nextcloud.hostName}`)";
          service = "nextcloud";
        };
      };
      services = {
        immich.loadBalancer.servers = [ { url = "http://${immich.host}:${toString immich.port}"; } ];
        nextcloud.loadBalancer.servers = [ { url = "http://127.0.0.1:8081"; } ];
      };
    };
  };

  systemd.services.traefik = {
    unitConfig.RequiresMountsFor = traefik.dataDir;
    serviceConfig = {
      LoadCredential = "cloudflare-dns-token:${config.sops.secrets."traefik/cloudflare-dns-token".path}";
      Environment = "CLOUDFLARE_DNS_API_TOKEN_FILE=%d/cloudflare-dns-token";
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
