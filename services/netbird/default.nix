{
  nixpkgs.overlays = [
    (_: prev: {
      netbird = prev.netbird.overrideAttrs {
        version = "0.85.1";
        src = prev.fetchFromGitHub {
          owner = "netbirdio";
          repo = "netbird";
          tag = "v0.85.1";
          hash = "sha256-2YULryoX6N0mqUV6hGZ2ThXb/0i4RPntmjA27CbihCU=";
        };
        vendorHash = "sha256-HooQ/3G0dgKlLw8aBdF4hznLjBC8DxdVw/4HJH8WPIE=";
      };
    })
  ];

  services.netbird.clients.v2 = {
    port = 51821;
    openFirewall = false;
    openInternalFirewall = false;
    config.DisableDNS = true;
  };
}
