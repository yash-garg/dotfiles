{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.services.authelia;
in
{
  options.${namespace}.services.authelia = {
    enable = mkEnableOption "Enable Authelia OIDC";
    domain = mkOpt types.str "yashgarg.dev" "Base domain for Authelia";
    host = mkOpt types.str "zenith" "Host for Authelia";
  };

  config = mkIf cfg.enable {
    sops.secrets =
      let
        secretAttrs = {
          sopsFile = lib.dots.get-file "secrets/authelia.yaml";
          owner = config.services.authelia.instances.main.user;
          inherit (config.services.authelia.instances.main) group;
          mode = "0600";
        };
      in
      {
        jwt-secret = secretAttrs;
        session-secret = secretAttrs;
        storage-secret = secretAttrs;
        hmac-secret = secretAttrs;
        ldap-secret = secretAttrs;
        notifier-settings = secretAttrs;
        user-settings = secretAttrs;
        oidc-key = secretAttrs // {
          sopsFile = lib.dots.get-file "secrets/oidc.key";
          format = "binary";
        };
      };

    services = {
      redis.servers.authelia = enabled // {
        port = ports.redis.authelia;
        unixSocketPerm = 770;
      };

      authelia.instances.main = enabled // {
        package =
          let
            web = pkgs.authelia.web.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [
                ./portal/login-layout.patch
                ./portal/english.patch
              ];
              postPatch = (old.postPatch or "") + ''
                cp ${./portal/login.css} src/layouts/login.css
                cp ${./portal/mountains.webp} src/layouts/mountains.webp
              '';
            });
          in
          (pkgs.authelia.override { authelia-web = web; }).overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              test -s internal/server/locales/en/portal.json
              find internal/server/locales -mindepth 1 -maxdepth 1 -type d ! -name en -exec rm -r -- {} +
            '';
          });
        environmentVariables = {
          AUTHELIA_AUTHENTICATION_BACKEND_LDAP_PASSWORD_FILE = config.sops.secrets.ldap-secret.path;
        };
        secrets = {
          jwtSecretFile = config.sops.secrets.jwt-secret.path;
          sessionSecretFile = config.sops.secrets.session-secret.path;
          storageEncryptionKeyFile = config.sops.secrets.storage-secret.path;
          oidcIssuerPrivateKeyFile = config.sops.secrets.oidc-key.path;
          oidcHmacSecretFile = config.sops.secrets.hmac-secret.path;
        };
        settings = import ./settings.nix { inherit lib config namespace; };
        settingsFiles = [ config.sops.secrets.notifier-settings.path ];
      };

      prometheus.scrapeConfigs = [
        {
          job_name = "authelia";
          static_configs = [
            { targets = [ "localhost:${toString ports.exporters.authelia}" ]; }
          ];
        }
      ];

    };

    users.users.${config.services.authelia.instances.main.user}.extraGroups = [ "redis-authelia" ];

    systemd.services.authelia-main = {
      after = [ "redis-authelia.service" ];
      requires = [ "redis-authelia.service" ];
    };

    dots.services.caddy.services.auth = {
      inherit (cfg) domain;
      upstream = "localhost:${toString ports.authelia}";
      auth = false;
      passAutheliaSession = true;
    };
  };
}
