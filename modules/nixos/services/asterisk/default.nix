{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.services.asterisk;

  # Private configuration stays encrypted as complete files.
  confFiles = {
    pjsip = "pjsip.conf";
    pjsip-jio = "pjsip_jio.conf";
    extensions = "extensions.conf";
  };
in
{
  options.${namespace}.services.asterisk = {
    enable = mkEnableOption "Asterisk PBX with JioFiber SIP trunk";

    domain =
      mkOpt types.str "yashgarg.dev"
        "Domain for the public SIP WebSocket endpoint (sip.<domain>)";
  };

  config = mkIf cfg.enable {
    # Keep credentials, line identities, and private addresses out of the Nix store.
    sops.secrets = mapAttrs' (
      key: file:
      nameValuePair "asterisk/${key}" {
        sopsFile = lib.dots.get-file "secrets/asterisk.yaml";
        inherit key;
        path = "/etc/asterisk/${file}";
        owner = "asterisk";
      }
    ) confFiles;

    # Ensure /etc/asterisk/ exists before sops activation writes into it
    environment.etc."asterisk/.keep".text = "";

    networking.firewall = {
      allowedUDPPorts = [ 5060 ];
      allowedTCPPorts = [
        5060
        5061
      ];
      allowedUDPPortRanges = [
        {
          # Keep this in sync with config/rtp.conf.
          from = 52000;
          to = 52200;
        }
      ];
    };

    # Delete call recordings after 90 days.
    systemd.tmpfiles.rules = [ "e /var/spool/asterisk/monitor - - - 90d" ];

    # Served by the localhost-only HTTP server in config/http.conf.
    services.prometheus.scrapeConfigs = [
      {
        job_name = "asterisk";
        metrics_path = "/asterisk/metrics";
        static_configs = [ { targets = [ "127.0.0.1:8088" ]; } ];
      }
    ];

    services.asterisk = enabled // {
      package = pkgs.asterisk;
      # The NixOS skeleton copies symlinks only once; old store targets can be GCed.
      # Read static documentation and sounds from the active package instead.
      extraConfig = ''
        astdatadir => ${config.services.asterisk.package}/var/lib/asterisk
      '';
      useTheseDefaultConfFiles = [ ];
      confFiles = mapAttrs (_: file: builtins.readFile file) {
        "modules.conf" = ./config/modules.conf;
        "http.conf" = ./config/http.conf;
        "rtp.conf" = ./config/rtp.conf;
        "indications.conf" = ./config/indications.conf;
        "prometheus.conf" = ./config/prometheus.conf;
      };
    };
  };
}
