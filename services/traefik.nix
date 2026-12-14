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

    # Distinct TLS options reject cross-host requests on shared connections.
    dynamicConfigOptions.tls.options.gproxy.sniStrict = true;
    dynamicConfigOptions.tls.options.cliproxy-lan.sniStrict = true;
    dynamicConfigOptions.http = {
      routers = {
        cliproxy-lan = {
          entryPoints = [ "websecure" ];
          rule = "Host(`cliproxy.${vars.domains.lab}`)";
          service = "cliproxy-lan";
          middlewares = [ "cliproxy-lan" ];
          tls.options = "cliproxy-lan";
        };
        gproxy = {
          rule = "Host(`gproxy.${vars.domains.lab}`)";
          service = "gproxy";
          middlewares = [ "gproxy" ];
          tls.options = "gproxy";
        };
        immich = {
          rule = "Host(`photos.${vars.domains.lab}`)";
          service = "immich";
        };
        nextcloud = {
          rule = "Host(`${nextcloud.hostName}`)";
          service = "nextcloud";
        };
      };
      # Use the socket peer, never forwarded headers or the whole NetBird subnet.
      middlewares.cliproxy-lan.ipAllowList.sourceRange = [ "10.0.0.0/24" ];
      middlewares.gproxy.ipAllowList.sourceRange = [
        "10.0.0.0/24"
        "100.83.104.184/32" # Misty (personal)
      ];
      services = {
        cliproxy-lan.loadBalancer.servers = [ { url = "http://127.0.0.1:8317"; } ];
        gproxy.loadBalancer.servers = [ { url = "http://127.0.0.1:8787"; } ];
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
