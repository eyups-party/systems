{
  config,
  lib,
  pkgs,
  ...
}:

let
  lanInterface = config.systemd.network.networks."10-lan".matchConfig.Name;
  lanSubnet = "10.0.0.0/24";
  printerName = "Canon_G2411";
in
{
  services = {
    printing = {
      enable = true;
      startWhenNeeded = false;
      listenAddresses = [
        "localhost:631"
        "10.0.0.10:631"
      ];
      allowFrom = [
        "localhost"
        lanSubnet
      ];
      browsing = true;
      browsed.enable = false;
      webInterface = false;
      drivers = [ pkgs.gutenprint ];
      extraConf = "ServerAlias ${config.networking.hostName}.local";
    };

    avahi = {
      enable = true;
      openFirewall = false;
      settings = {
        server = {
          allow-interfaces = [ lanInterface ];
          use-ipv6 = false;
        };
        publish = {
          disable-publishing = false;
          disable-user-service-publishing = false;
          publish-addresses = true;
        };
      };
    };

    colord.enable = false;
  };

  networking.firewall.extraInputRules = ''
    iifname "${lanInterface}" ip saddr ${lanSubnet} tcp dport 631 accept
    iifname "${lanInterface}" ip saddr ${lanSubnet} udp dport 5353 accept
  '';

  systemd.services.cups = {
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
  };

  hardware.printers = {
    ensureDefaultPrinter = printerName;
    ensurePrinters = [
      {
        name = printerName;
        description = "Canon PIXMA G2411";
        deviceUri = "usb://Canon/G2010%20series";
        model = "gutenprint.${lib.versions.majorMinor (lib.getVersion pkgs.gutenprint)}://bjc-PIXMA-G2400/expert";
        ppdOptions = {
          PageSize = "A4";
          printer-is-shared = "true";
        };
      }
    ];
  };

  # Keep the TLS identity across boots, not the regenerated queue or print jobs.
  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/cups/ssl";
      mode = "0700";
    }
  ];
}
