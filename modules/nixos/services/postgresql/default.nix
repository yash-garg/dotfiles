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
  cfg = srv.postgres;
  pg = config.services.postgresql;
  checkClusterVersion = ''
    dataDir=${escapeShellArg pg.dataDir}
    if [[ -e "$dataDir/PG_VERSION" ]]; then
      if [[ "$(<"$dataDir/PG_VERSION")" != ${escapeShellArg pg.package.psqlSchema} ]]; then
        echo "Expected PostgreSQL ${pg.package.psqlSchema} in $dataDir. Check the cluster version before switching." >&2
        exit 1
      fi
    else
      for cluster in ${escapeShellArg (builtins.dirOf pg.dataDir)}/[0-9]*; do
        if [[ -f "$cluster/PG_VERSION" ]]; then
          echo "Found PostgreSQL data in $cluster. Migrate it to $dataDir before switching." >&2
          exit 1
        fi
      done
    fi
  '';
  exporterUser = "postgres-exporter";
  appOwners = filter (user: user.ensureDBOwnership) config.services.postgresql.ensureUsers;
  quoteIdentifier = name: "\"${replaceStrings [ "\"" ] [ "\"\"" ] name}\"";
in
{
  options.${namespace}.services.postgres = {
    enable = mkEnableOption "Enable postgresql service";
    package = mkOpt types.package pkgs.postgresql_18 "The package to use for postgresql";
    port = mkOpt types.int ports.postgres "The port for the postgresql service";
    backup = {
      enable = mkEnableOption "Enable restic backup for PostgreSQL";
      url =
        mkOpt types.str "06a4a54ded73aeb04fb12c679a65ed78.r2.cloudflarestorage.com"
          "Restic repository URL";
      repositoryPath = mkOpt types.str "postgresql" "S3 bucket and optional prefix for this cluster";
    };
  };

  config = mkIf cfg.enable {
    services = {
      postgresql = enabled // {
        inherit (cfg) package;
        settings = {
          port = cfg.port;
          # enableTCPIP = false still listens on localhost in nixpkgs.
          listen_addresses = mkForce "";
        };
        authentication = mkForce ''
          local all      postgres         peer
          local postgres ${exporterUser} peer
          local sameuser all              peer
        '';
        ensureUsers = [
          {
            name = exporterUser;
            ensureClauses = {
              login = true;
              superuser = false;
              createdb = false;
              createrole = false;
              replication = false;
              bypassrls = false;
            };
          }
        ];
      };

      postgresqlBackup = mkIf cfg.backup.enable {
        inherit (cfg.backup) enable;
        backupAll = true;
        compression = "none";
        # Restic's timer starts the dump as a required oneshot dependency.
        startAt = if srv.restic.enable then [ ] else "*-*-* 00:00:00";
        pgdumpAllOptions = "--port=${toString cfg.port}";
      };

      prometheus = {
        exporters.postgres = {
          enable = true;
          user = exporterUser;
          listenAddress = "127.0.0.1";
          port = ports.exporters.postgres;
          dataSourceName = "user=${exporterUser} dbname=postgres host=/run/postgresql port=${toString cfg.port} sslmode=disable";
        };
        scrapeConfigs = [
          {
            job_name = "postgres_exporter";
            static_configs = [ { targets = [ "127.0.0.1:${toString ports.exporters.postgres}" ]; } ];
          }
        ];
      };

      restic.backups.postgresql = mkIf (cfg.backup.enable && srv.restic.enable) (
        srv.restic.mkBackup "postgresql" {
          paths = [ "${config.services.postgresqlBackup.location}/all.sql" ];
          repository = "s3:${cfg.backup.url}/${cfg.backup.repositoryPath}";
          runCheck = true;
        }
      );
    };

    # Check before activation stops the old server and before initdb on a direct boot.
    system.preSwitchChecks.postgresql = ''
      if [[ "$2" != dry-activate ]]; then
        ${checkClusterVersion}
      fi
    '';
    systemd.services.postgresql.preStart = mkBefore checkClusterVersion;

    systemd.services.postgresql-setup.script = mkAfter ''
      psql -X --dbname=postgres --set=ON_ERROR_STOP=1 --single-transaction --file=- <<'SQL'
      SELECT format('ALTER ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS', rolname)
        FROM pg_roles WHERE rolname IN ('root', 'yash')
      \gexec

      GRANT pg_monitor TO "${exporterUser}";
      GRANT CONNECT ON DATABASE postgres TO "${exporterUser}";
      ${concatMapStringsSep "\n" (
        user:
        let
          name = quoteIdentifier user.name;
        in
        ''
          ALTER ROLE ${name} NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
          REVOKE CONNECT, TEMPORARY ON DATABASE ${name} FROM PUBLIC;
        ''
      ) appOwners}
      SQL
    '';

    systemd.services.prometheus-postgres-exporter = {
      after = [ "postgresql.target" ];
      wants = [ "postgresql.target" ];
    };

    systemd.services.restic-backups-postgresql = mkIf (cfg.backup.enable && srv.restic.enable) {
      requires = [ "postgresqlBackup.service" ];
      after = [ "postgresqlBackup.service" ];
    };
  };
}
