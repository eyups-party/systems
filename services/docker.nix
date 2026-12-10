{
  virtualisation = {
    docker = {
      enable = true;
      daemon.settings = {
        ip = "127.0.0.1";
        default-network-opts.bridge."com.docker.network.bridge.host_binding_ipv4" = "127.0.0.1";
      };
    };
    oci-containers.backend = "docker";
  };

  # NixOS runs Docker's managed containerd, which stores its images under Docker's data-root.
  environment.persistence."/nix/persist".directories = [
    {
      directory = "/var/lib/docker";
      mode = "0710";
    }
  ];
  systemd.services.docker.unitConfig.RequiresMountsFor = "/var/lib/docker";
}
