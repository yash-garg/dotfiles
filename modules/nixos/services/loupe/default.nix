{
  config,
  lib,
  namespace,
  ...
}:
with lib;
with lib.${namespace};
let
  srv = config.${namespace}.services;
  cfg = srv.loupe;
in
{
  options.${namespace}.services.loupe = {
    enable = mkEnableOption "Loupe: Camera RAW & JPEG Gallery";
    domain = mkOpt types.str "ipx.ovh" "The domain name for the loupe service";
    subdomain = mkOpt types.str "dcim" "The subdomain for the loupe service";
    dir = mkOpt types.str "/mnt/camera" "Root directory of camera photos to serve";
    cacheDir = mkOpt types.str "/var/cache/loupe" "Cache directory for thumbnails, previews, and EXIF index";
    dataDir = mkOpt types.str "/var/lib/loupe" "Persistent data directory for share links";
    port = mkOpt types.int ports.loupe "Port for the loupe service";
    rescanInterval = mkOpt types.str "60s" "Background rescan interval";
    user = mkOpt types.str "loupe" "User account under which loupe runs";
    group = mkOpt types.str "users" "Group under which loupe runs";
    backup = {
      enable = mkEnableOption "Enable restic backup for Loupe camera directory";
      url = mkOpt types.str "s3.eu-central-003.backblazeb2.com" "Restic repository URL";
      repositoryPath =
        mkOpt types.str "immich-backup-nova/external"
          "Restic repository path (defaults to existing camera backup repo)";
    };
  };

  config = mkIf cfg.enable {
    sops.secrets.loupe-restic = mkIf (cfg.backup.enable && srv.restic.enable) {
      sopsFile = lib.dots.get-file "secrets/immich.yaml";
      key = "restic";
    };

    services = {
      loupe = enabled // {
        inherit (cfg)
          dir
          cacheDir
          dataDir
          rescanInterval
          user
          group
          ;
        listen = "127.0.0.1:${toString cfg.port}";
      };

      restic.backups.loupe = mkIf (cfg.backup.enable && srv.restic.enable) (
        srv.restic.mkBackup "loupe" {
          environmentFile = config.sops.secrets.loupe-restic.path;
          paths = [ cfg.dir ];
          repository = "s3:${cfg.backup.url}/${cfg.backup.repositoryPath}";
          timerConfig = {
            OnCalendar = "Sun *-*-* 03:00";
            Persistent = true;
          };
        }
      );
    };

    systemd.services.loupe = {
      unitConfig.RequiresMountsFor = [ cfg.dir ];
      serviceConfig.UMask = mkForce "0002";
    };

    dots.services.caddy.services.${cfg.subdomain} = {
      inherit (cfg) domain;
      upstream = "localhost:${toString cfg.port}";
      auth = true;
    };
  };
}
