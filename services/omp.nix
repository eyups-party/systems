{
  config,
  pkgs,
  vars,
  ...
}:

# OMP runs on the host as the omp user; its profile (~/.omp/agent) is copied from the Mac, not managed by Nix.

{
  # Own key, revocable on its own; the profile reads the file with `apiKey: "!cat …"`.
  sops.secrets."omp/cliproxy-api-key" = {
    owner = "omp";
    restartUnits = [ "cliproxyapi.service" ];
  };

  services = {
    # OpenBot sends the container path /data/OpenBot/Agents/<agent> as the ACP cwd; without it on the
    # host, OMP's tools fail. autofs binds any such path to /home/omp/openbot on first use.
    autofs = {
      enable = true;
      autoMaster = ''
        /data/OpenBot/Agents file:${pkgs.writeText "openbot-agents.map" "* -fstype=bind :/home/omp/openbot\n"}
      '';
    };

    cliproxyapi.settings.access.api-keys = [
      { _secret = config.sops.secrets."omp/cliproxy-api-key".path; }
    ];

    restic.backups.b2 = {
      paths = [ "/home/omp" ];
      exclude = [
        "/home/omp/.cache"
        "/home/omp/.bun"
        "/home/omp/**/node_modules"
      ];
    };
  };

  users.users.omp = {
    isNormalUser = true;
    uid = 1100;
    openssh.authorizedKeys.keys = vars.user.sshPublicKeys;
    packages = with pkgs; [
      bun
      ctx7
      gh
      just
      nixd
      omp
      opensrc
      typescript-language-server
    ];
  };

  systemd.tmpfiles.rules = [ "d /home/omp/openbot 0700 omp users" ];

  # OMP's modified keys and OSC notifications need these inside tmux.
  # NixOS defaults escape-time to 500 ms, which delays Escape in the OMP TUI.
  programs.tmux = {
    enable = true;
    escapeTime = 10;
    extraConfig = ''
      set -g extended-keys on
      set -g allow-passthrough on
    '';
  };

  environment.persistence."/nix/persist".directories = [
    {
      directory = "/home/omp";
      user = "omp";
      group = "users";
      mode = "0700";
    }
  ];
}
