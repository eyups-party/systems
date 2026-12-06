{ inputs, vars, ... }:

{
  imports = [ inputs.impermanence.nixosModules.impermanence ];

  environment.persistence."/nix/persist" = {
    hideMounts = true;

    directories = [
      "/var/log"
      "/var/lib/nixos"
      "/var/lib/systemd/coredump"
      "/var/lib/systemd/timers"
    ];

    files = [ "/etc/machine-id" ];

    users.${vars.user.name} = {
      directories = [
        ".local/share"
        ".local/state"
        ".config/sops"
        {
          directory = ".ssh";
          mode = "0700";
        }
      ];
      files = [ ".zsh_history" ];
    };
  };

  services.openssh.hostKeys = [
    {
      path = "/nix/persist/etc/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
  ];
}
