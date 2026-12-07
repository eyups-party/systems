{
  services.netbird.clients.v2 = {
    port = 51821;
    interface = "wt-v2";
    openFirewall = false;
    openInternalFirewall = false;
    config.DisableDNS = true;
    environment.NB_MANAGEMENT_URL = "https://api.netbird.io:443";
  };
}
