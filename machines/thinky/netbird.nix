{ config, ... }:

let
  client = config.services.netbird.clients.v2;
in
{
  imports = [ ../../services/netbird-cloud.nix ];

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
