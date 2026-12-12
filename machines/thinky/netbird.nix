{
  config,
  pkgs,
  ...
}:

let
  client = config.services.netbird.clients.v2;
in
{
  imports = [ ../../services/netbird ];

  services.netbird.package = pkgs.netbird.overrideAttrs {
    version = "0.85.1";
    src = pkgs.fetchFromGitHub {
      owner = "netbirdio";
      repo = "netbird";
      tag = "v0.85.1";
      hash = "sha256-2YULryoX6N0mqUV6hGZ2ThXb/0i4RPntmjA27CbihCU=";
    };
    vendorHash = "sha256-HooQ/3G0dgKlLw8aBdF4hznLjBC8DxdVw/4HJH8WPIE=";
  };
  services.netbird.clients.v2.environment.NB_NFTABLES_TABLE = "netbird-v2";

  networking.firewall.interfaces.${client.interface} = {
    allowedTCPPorts = [
      22
      443
    ];
    allowedUDPPorts = [ 443 ];
  };

  environment.persistence."/nix/persist".directories = [
    {
      directory = client.dir.state;
      user = client.user.name;
      group = client.user.group;
      mode = "0700";
    }
  ];
}
