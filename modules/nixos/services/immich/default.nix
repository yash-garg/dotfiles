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
  srv = config.${namespace}.services;
  cfg = srv.immich;
in
{
  options.${namespace}.services.immich = {
    enable = mkEnableOption "Enable Immich: Photo Management System";
    domain = mkOpt types.str "ipx.ovh" "The domain name for the immich service";
    mediaDir = mkOpt types.str "/var/lib/immich" "The directory for the immich media";
    externalDir =
      mkOpt (types.nullOr types.str) null
        "Directory used as an external library, backed up separately from mediaDir when backup is enabled";
    port = mkOpt types.int ports.immich.webui "Port for the immich service";
    backup = {
      enable = mkEnableOption "Enable restic backup for Immich";
      url = mkOpt types.str "s3.eu-central-003.backblazeb2.com" "Restic repository URL";
    };
  };

  config = mkIf cfg.enable {
    sops.secrets =
      let
        defaultAttrs = {
          sopsFile = lib.dots.get-file "secrets/immich.yaml";
          owner = config.services.immich.user;
        };
      in
      {
        immich-client-id = defaultAttrs // {
          key = "client_id";
        };

        immich-client-secret = defaultAttrs // {
          key = "client_secret";
        };

        immich-restic = defaultAttrs // {
          key = "restic";
        };
      };

    sops.templates."immich-config.json" = {
      file = (pkgs.formats.json { }).generate "immich.json" config.services.immich.settings;
      owner = config.services.immich.user;
    };

    services = {
      immich = enabled // {
        inherit (cfg) port;
        # GPU access for machine learning
        accelerationDevices = [ "/dev/dri/renderD128" ];
        database = enabled // {
          createDB = true;
        };
        environment = {
          IMMICH_API_METRICS_PORT = toString ports.exporters.immich;
          IMMICH_CONFIG_FILE = mkForce config.sops.templates."immich-config.json".path;
          IMMICH_HOST = mkForce "0.0.0.0";
          IMMICH_IGNORE_MOUNT_CHECK_ERRORS = "true";
          IMMICH_MICROSERVICES_METRICS_PORT = toString ports.immich.microservices;
          IMMICH_TELEMETRY_INCLUDE = "all";
          IMMICH_TRUSTED_PROXIES = trustedProxies.commaSeparated;
        };
        openFirewall = false;
        machine-learning = enabled // {
          host = "127.0.0.1";
          port = ports.immich.machine-learning;
          environment.HF_XET_CACHE = "/var/cache/immich/huggingface-xet";
        };
        mediaLocation = cfg.mediaDir;
        redis = enabled;
        settings = {
          backup.database.enabled = true;
          machineLearning.urls = [ config.services.immich.environment.IMMICH_CONFIG_MACHINE_LEARNING_URLS ];
          job = {
            faceDetection.concurrency = 10;
            thumbnailGeneration.concurrency = 50;
          };
          newVersionCheck.enabled = false;
          oauth = {
            autoLaunch = true;
            autoRegister = true;
            buttonText = "Login with Authelia";
            clientId = config.sops.placeholder.immich-client-id;
            clientSecret = config.sops.placeholder.immich-client-secret;
            enabled = true;
            issuerUrl = "https://auth.${cfg.domain}/.well-known/openid-configuration";
            mobileOverrideEnabled = false;
            scope = "openid email profile";
            signingAlgorithm = "RS256";
            storageLabelClaim = "preferred_username";
          };
          passwordLogin.enabled = false;
          server.externalDomain = "https://photos.${cfg.domain}";
        };
      };

      prometheus.scrapeConfigs = [
        {
          job_name = "immich";
          static_configs = [
            {
              targets = [ "127.0.0.1:${toString ports.exporters.immich}" ];
              labels.worker = "api";
            }
            {
              targets = [ "127.0.0.1:${toString ports.immich.microservices}" ];
              labels.worker = "microservices";
            }
          ];
        }
      ];

      restic.backups.immich = mkIf (cfg.backup.enable && srv.restic.enable) (
        srv.restic.mkBackup "immich" {
          environmentFile = config.sops.secrets.immich-restic.path;
          exclude = [ "${cfg.mediaDir}/encoded-video" ];
          paths = [ cfg.mediaDir ];
          repository = "s3:${cfg.backup.url}/immich-backup-nova";
          timerConfig.OnCalendar = "weekly";
        }
      );

      restic.backups.immich-external =
        mkIf (cfg.backup.enable && srv.restic.enable && cfg.externalDir != null)
          (
            srv.restic.mkBackup "immich-external" {
              environmentFile = config.sops.secrets.immich-restic.path;
              paths = [ cfg.externalDir ];
              repository = "s3:${cfg.backup.url}/immich-backup-nova/external";
              timerConfig = {
                OnCalendar = "Sun *-*-* 03:00";
                Persistent = true;
              };
            }
          );
    };

    dots.services.caddy.services.photos = {
      inherit (cfg) domain;
      upstream = "localhost:${toString cfg.port}";
      auth = false;
    };

    systemd.tmpfiles.rules =
      let
        inherit (config.services.immich) user;
        inherit (config.services.immich) group;
      in
      [
        "d ${cfg.mediaDir} 0775 ${user} ${group} -"
      ];

    users.users.immich.extraGroups = [
      "video"
      "render"
    ];
  };
}
