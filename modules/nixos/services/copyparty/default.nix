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
  cfg = config.${namespace}.services.copyparty;
  volumeType = types.submodule {
    options = {
      path = mkOpt types.path null "The path to serve";
      access = mkOpt types.attrs { } "The access control rules";
    };
  };
in
{
  options.${namespace}.services.copyparty = {
    enable = mkEnableOption "copyparty: portable file server";
    domain = mkOpt types.str "ipx.ovh" "The domain to serve copyparty on";
    user = mkOpt types.str "copyparty" "The user to run copyparty as";
    group = mkOpt types.str "copyparty" "The group to run copyparty as";
    port = mkOpt types.int ports.copyparty "The port for copyparty";
    package = mkOpt types.package (pkgs.copyparty.override {
      withHashedPasswords = false;
      withCertgen = false;
      withThumbnails = false;
      withFastThumbnails = true;
      withMediaProcessing = false;
      withBasicAudioMetadata = false;
      withZeroMQ = false;
      withFTP = false;
      withTFTP = false;
      withFTPS = false;
      withSMB = false;
      withMagic = false;
    }) "The package to use for copyparty";
    volumes = mkOpt (types.attrsOf volumeType) { } "The volumes to serve";
    extraSettings = mkOpt types.attrs { } "Extra settings to pass to copyparty";
    waitForMounts =
      mkOpt (types.listOf types.str) [ ]
        "List of systemd mount unit names to wait for (e.g., [\"mnt-books.mount\" \"mnt-photos.mount\"])";
  };

  config = mkIf cfg.enable {
    services = {
      copyparty = enabled // {
        inherit (cfg)
          package
          user
          group
          volumes
          ;
        mkHashWrapper = true;
        settings = {
          i = "127.0.0.1";
          p = toString cfg.port;
          theme = 2;
          e2dsa = true;
          e2ts = true;
          re-maxage = 3600;
          stats = true;
          shr = "/share";
          no-robots = true;
          idp-h-usr = "Remote-User";
          idp-store = 2;
          xff-src = "127.0.0.1/32";
          xff-hdr = "X-Forwarded-For";
          rproxy = 1;
        }
        // cfg.extraSettings;
      };

      prometheus = mkIf config.services.prometheus.enable {
        exporters.blackbox = enabled // {
          listenAddress = "127.0.0.1";
          configFile = (pkgs.formats.yaml { }).generate "blackbox.yml" {
            modules.copyparty = {
              prober = "http";
              http = {
                method = "HEAD";
                valid_status_codes = [ 200 ];
                follow_redirects = false;
              };
            };
          };
        };
        scrapeConfigs = [
          {
            job_name = "copyparty";
            metrics_path = "/probe";
            params = {
              module = [ "copyparty" ];
              target = [ "http://127.0.0.1:${toString cfg.port}/.cpr/copyparty.gif" ];
            };
            static_configs = [
              { targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.blackbox.port}" ]; }
            ];
          }
        ];
      };
    };

    dots.services.caddy.services.fs = {
      inherit (cfg) domain;
      upstream = "${config.services.copyparty.settings.i}:${toString cfg.port}";
    };

    users.users = mkIf (cfg.user == "copyparty") {
      copyparty = {
        inherit (cfg) group;
        description = "copyparty daemon user";
        isSystemUser = true;
      };
    };

    users.groups = mkIf (cfg.group == "copyparty") {
      copyparty = { };
    };

    # The local HTTP probe only needs an ordinary TCP socket.
    systemd.services.prometheus-blackbox-exporter = mkIf config.services.prometheus.enable {
      serviceConfig.AmbientCapabilities = mkForce [ ];
    };

    # Make copyparty wait for mount units to be available
    systemd.services.copyparty = mkIf (cfg.waitForMounts != [ ]) {
      after = cfg.waitForMounts;
      requires = cfg.waitForMounts;
    };
  };
}
