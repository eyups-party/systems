{ vars, ... }:

let
  lan = {
    matchConfig.Name = "enp3s0";
    address = [ "10.0.0.10/24" ];
    gateway = [ "10.0.0.1" ];
  };
in
{
  networking = {
    hosts."10.0.0.10" = [ "gproxy.${vars.domains.lab}" ];
    useNetworkd = true;
    useDHCP = false;
    nftables.enable = true;
  };

  # Loopback is already trusted by the NixOS firewall; split DNS clients use LAN IPv4.
  networking.firewall.extraInputRules = ''
    iifname "${lan.matchConfig.Name}" ip saddr 10.0.0.0/24 tcp dport { 80, 443 } accept
    iifname "${lan.matchConfig.Name}" ip saddr 10.0.0.0/24 udp dport 443 accept
  '';

  systemd.network.networks."10-lan" = lan // {
    # The router answers only for the local domain; everything else goes to the global resolvers.
    dns = [ "10.0.0.1" ];
    domains = [ "~sengozhome" ];
    networkConfig = {
      IPv6AcceptRA = true;
      DNSOverTLS = false;
      DNSDefaultRoute = false;
    };
    ipv6AcceptRAConfig = {
      DHCPv6Client = false;
      UseDNS = false;
    };
    linkConfig.RequiredForOnline = "routable";
  };

  services.resolved.settings.Resolve = {
    DNS = [
      "9.9.9.9#dns.quad9.net"
      "149.112.112.112#dns.quad9.net"
      "2620:fe::fe#dns.quad9.net"
      "2620:fe::9#dns.quad9.net"
    ];
    DNSOverTLS = true;
    Domains = [ "~." ];
  };

  # The router hands out a public IPv6 prefix; only link-local and ULA sources may open connections.
  networking.nftables.tables.lan-ipv6 = {
    family = "ip6";
    content = ''
      chain input {
        type filter hook input priority filter - 1;
        iifname "enp3s0" ip6 saddr != { fe80::/10, fda4:b2e2:3447::/48 } ct state new drop
      }
    '';
  };

  boot.initrd = {
    network.enable = true;
    network.ssh = {
      enable = true;
      hostKeys = [ "/nix/secret/initrd/ssh_host_ed25519_key" ];
      authorizedKeys = vars.user.sshPublicKeys;
    };

    # The initrd has no firewall, so it stays IPv4-only.
    systemd.network.networks."10-lan" = lan // {
      networkConfig = {
        IPv6AcceptRA = false;
        LinkLocalAddressing = "no";
      };
    };
    systemd.users.root.shell = "/bin/systemd-tty-ask-password-agent";
  };
}
