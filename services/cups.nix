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
  printerUri = "usb://Canon/G2010%20series";
  maintenancePage =
    pkgs.runCommand "printer-maintenance.pdf" { nativeBuildInputs = [ pkgs.librsvg ]; }
      ''
        sed -n '/^<svg /,/^<\/svg>/p' ${./cups/report-page.html} |
          rsvg-convert --format=pdf --output="$out"
      '';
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

  systemd = {
    services = {
      cups = {
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
      };

      printer-maintenance = {
        description = "Print the Canon maintenance pattern";
        requires = [ "cups.service" ];
        after = [ "cups.service" ];
        path = [
          config.services.printing.package
          pkgs.coreutils
        ];
        environment = {
          CUPS_SERVER = "/run/cups/cups.sock";
          LC_ALL = "C";
          REPORT_PAGE = maintenancePage;
        };
        serviceConfig = {
          Type = "oneshot";
          User = "cups";
          TimeoutStartSec = "3min";
          TimeoutStopSec = "15s";
          NoNewPrivileges = true;
          ProtectHome = true;
          ProtectSystem = "strict";
        };
        script = ''
          status=$(timeout 10s lpstat -p ${printerName})
          queued=$(timeout 10s lpstat -o ${printerName})
          if [[ $status != "printer ${printerName} is idle."* || -n $queued ]]; then
            echo "Skipping maintenance: the printer queue is not idle and empty."
            exit 0
          fi

          devices=$(timeout 10s lpinfo --include-schemes usb --timeout 5 -v)
          case $'\n'$devices$'\n' in
            *$'\n'"direct ${printerUri}"[?$'\n']*) ;;
            *)
              echo "Skipping maintenance: the USB printer is unavailable."
              exit 0
              ;;
          esac

          submission=$(timeout 10s lp -d ${printerName} -t "Printer maintenance" \
            -o job-cancel-after=60 "$REPORT_PAGE")
          if [[ ! $submission =~ ^request\ id\ is\ (${printerName}-[0-9]+)\  ]]; then
            printf 'Unexpected CUPS submission response: %s\n' "$submission" >&2
            exit 1
          fi
          job="''${BASH_REMATCH[1]}"

          # CUPS times out active jobs; cancel this job explicitly if it stays queued.
          trap 'timeout 8s cancel "$job"' EXIT
          trap 'exit 1' HUP INT TERM
          deadline=$((SECONDS + 90))
          while (( SECONDS < deadline )); do
            queued=$(timeout 10s lpstat -o ${printerName})
            if [[ $'\n'$queued != *$'\n'"$job "* ]]; then
              trap - EXIT
              exit 0
            fi
            sleep 3
          done
          echo "Maintenance job $job timed out; cancelling it." >&2
          exit 1
        '';
      };
    };

    timers.printer-maintenance = {
      description = "Schedule Canon maintenance prints";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "Tue,Fri *-*-* 11:00:00";
        Persistent = false;
      };
    };
  };

  hardware.printers = {
    ensureDefaultPrinter = printerName;
    ensurePrinters = [
      {
        name = printerName;
        description = "Canon PIXMA G2411";
        deviceUri = printerUri;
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
