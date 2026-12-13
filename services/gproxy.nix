{ pkgs, ... }:

let
  version = "4.3.5";
  archive = pkgs.fetchurl {
    url = "https://github.com/LeenHawk/gproxy/releases/download/v${version}/gproxy-linux-x86_64-musl.zip";
    hash = "sha256-NzeZPCCskDSXWPg9/PdTGokGTG6ZZRfAiKh2DlwQkEE=";
  };
  gproxy = pkgs.runCommand "gproxy-${version}" { } ''
    mkdir -p $out/bin
    ${pkgs.unzip}/bin/unzip -p ${archive} gproxy > $out/bin/gproxy
    chmod 0555 $out/bin/gproxy
  '';
  state = "/var/lib/gproxy";
in
{
  users.groups.gproxy = { };
  users.users.gproxy = {
    isSystemUser = true;
    group = "gproxy";
    home = state;
  };

  environment.persistence."/nix/persist".directories = [
    {
      directory = state;
      user = "gproxy";
      group = "gproxy";
      mode = "0700";
    }
  ];

  systemd.services.gproxy = {
    description = "GProxy local LLM gateway";
    wantedBy = [ "multi-user.target" ];
    unitConfig.RequiresMountsFor = state;
    serviceConfig = {
      User = "gproxy";
      Group = "gproxy";
      WorkingDirectory = state;
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 5;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ReadWritePaths = [ state ];
      # Upstream prints any automatically minted credentials to stdout.
      StandardOutput = "null";
      StandardError = "journal";
    };
    environment.GPROXY_UPDATE_CHECK_INTERVAL = "0";
    script = ''
      set -eu
      ${pkgs.util-linux}/bin/mountpoint -q ${state}
      # Never substitute a new encryption key for an existing database.
      if ! test -e gproxy.db; then
        for file in master.key initial-password initial-api-key; do
          if ! test -e "$file"; then
            ${pkgs.openssl}/bin/openssl rand -hex 32 > "$file.tmp"
            mv "$file.tmp" "$file"
          fi
        done
        # Supplying this password on subsequent starts would reset the admin.
        GPROXY_ADMIN_PASSWORD=$(<initial-password)
        GPROXY_BOOTSTRAP_ADMIN_API_KEY=$(<initial-api-key)
        test -n "$GPROXY_ADMIN_PASSWORD" && test -n "$GPROXY_BOOTSTRAP_ADMIN_API_KEY" || exit 1
        export GPROXY_ADMIN_PASSWORD GPROXY_BOOTSTRAP_ADMIN_API_KEY
      fi
      GPROXY_MASTER_KEY=$(<master.key)
      test "''${#GPROXY_MASTER_KEY}" = 64
      export GPROXY_MASTER_KEY
      exec ${gproxy}/bin/gproxy serve --host 127.0.0.1 --port 8787 --data-dir ${state}
    '';
  };
}
