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
  cfg = config.${namespace}.services.sftpgo;
  inherit (config.${namespace}.services.caddy) domain;
  port = ports.sftpgo;
  readPermissions = [
    "list"
    "download"
  ];
  group = name: shareNames: permissions: {
    inherit name;
    virtual_folders = map (name: {
      inherit name;
      virtual_path = "/${name}";
      quota_size = -1;
      quota_files = -1;
    }) shareNames;
    user_settings = {
      permissions = {
        "/" = [ "list" ];
      }
      // genAttrs (map (name: "/${name}") shareNames) (
        share: if elem share cfg.readOnlyShares then readPermissions else permissions
      );
      filters = {
        web_client = lib.optional (name != "writers") "shares-disabled";
        # Dotfiles include the old server's history on these volumes.
        file_patterns = [
          {
            path = "/";
            denied_patterns = [
              ".*"
              "*.PARTIAL"
            ];
            deny_policy = 1;
          }
        ];
      };
    };
  };
  user = username: groupName: {
    inherit username;
    status = 1;
    home_dir = "${config.services.sftpgo.dataDir}/homes/${username}";
    permissions."/" = [ "list" ];
    groups = [
      {
        name = groupName;
        type = 1; # primary group
      }
    ];
  };
in
{
  options.${namespace}.services.sftpgo = {
    enable = mkEnableOption "the SFTPGo WebClient";
    shares =
      mkOpt (types.attrsOf types.externalPath) { }
        "Local directories keyed by WebClient folder name";
    readerShares = mkOpt (types.listOf (
      types.enum (attrNames cfg.shares)
    )) [ ] "Shares that members of the readers group can list and download";
    readOnlyShares =
      mkOpt (types.listOf (
        types.enum (attrNames cfg.shares)
      )) [ ] "Shares that stay read-only for members of the writers group";
    writablePaths =
      mkOpt (types.listOf types.externalPath) (attrValues cfg.shares)
        "Directories to mount before startup and allow writes to inside the service sandbox";
    users =
      mkOpt
        (types.attrsOf (
          types.enum [
            "readers"
            "writers"
          ]
        ))
        { }
        "Primary groups for users provisioned at startup. Assign readers to demote an existing writer.";
    uid = mkOpt (types.nullOr types.int) null "Service UID used for filesystem access";
    extraGroups =
      mkOpt (types.listOf types.str) [ ]
        "Supplementary filesystem groups for the service account";
  };

  config = mkIf cfg.enable {
    sops.secrets.sftpgo-oidc = {
      sopsFile = lib.dots.get-file "secrets/sftpgo.yaml";
      owner = "sftpgo";
      restartUnits = [ "sftpgo.service" ];
    };

    users.users.sftpgo = {
      inherit (cfg) uid extraGroups;
    };
    systemd.services.sftpgo = {
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      unitConfig.RequiresMountsFor = cfg.writablePaths;
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = "15s";
        # Readable uploads so Immich can scan the camera share (its service
        # runs with PrivateUsers, so supplementary groups are not reliable).
        UMask = mkForce "0022";
      };
    };

    services.sftpgo = {
      enable = true;
      extraArgs = [ "--loaddata-mode=0" ]; # apply declared permissions on every start
      extraReadWriteDirs = cfg.writablePaths;
      settings.httpd.bindings = [
        {
          address = "127.0.0.1";
          inherit port;
          enable_web_admin = false;
          enable_rest_api = false;
          render_openapi = false;
          disabled_login_methods = 8; # WebClient password form
          proxy_allowed = [ "127.0.0.1" ];
          client_ip_proxy_header = "X-Forwarded-For";
          oidc = {
            config_url = "https://auth.${domain}";
            redirect_base_url = "https://fs.${domain}";
            client_id = "sftpgo";
            client_secret_file = config.sops.secrets.sftpgo-oidc.path;
            username_field = "preferred_username";
            scopes = [
              "openid"
              "profile"
            ];
          };
        }
      ];
      loadDataFile = (pkgs.formats.json { }).generate "sftpgo-accounts.json" {
        version = 17;
        # The WebClient requires an admin record to finish first-run setup.
        # This disabled account has a random verifier with no corresponding password.
        admins = [
          {
            username = "bootstrap";
            status = 0;
            permissions = [ "view_status" ];
            password = "$argon2id$v=19$m=65536,t=3,p=1$L07xMCDQgIO/Le+rlFQwjg$1z63t41VZt0jA3o7zN4cpbnCJR92H2fdVT+48YPEfIA";
          }
        ];
        folders = lib.mapAttrsToList (name: mapped_path: { inherit name mapped_path; }) cfg.shares;
        groups = [
          (group "readers" cfg.readerShares readPermissions)
          (group "writers" (attrNames cfg.shares) (
            readPermissions
            ++ [
              "upload"
              "overwrite"
              "delete"
              "rename"
              "create_dirs"
              "copy"
            ]
          ))
        ];
        users = mapAttrsToList user cfg.users;
        # After Authelia admits an internal user, provision a reader on first sign-in.
        event_actions = [
          {
            name = "provision-reader";
            type = 13; # Identity Provider account check
            options.idp_config = {
              mode = 1; # only create missing accounts
              template_user = builtins.toJSON (user "{{.Name}}" "readers");
            };
          }
        ];
        event_rules = [
          {
            name = "webclient-login";
            status = 1;
            trigger = 7; # Identity Provider login
            conditions.idp_login_event = 1; # users
            actions = [
              {
                name = "provision-reader";
                order = 1;
                relation_options.execute_sync = true;
              }
            ];
          }
        ];
      };
    };

    dots.services.caddy.services.fs = {
      upstream = "127.0.0.1:${toString port}";
      auth = false; # The WebClient uses Authelia via OIDC.
      extraConfig = ''
        @entry {
          method GET
          path / /web /web/ /web/client /web/client/
        }
        redir @entry /web/client/files 302

        # Keep the requested folder when SFTPGo asks a visitor to sign in.
        @files {
          method GET
          path /web/client/files
        }
        header @files >Location ^/web/client/login$ /web/client/login?next={%uri}

        # Show SFTPGo's retry button after a logout or failed OIDC callback.
        @loginResult path /web/client/logout /web/oidc/redirect
        header @loginResult >Location ^/web/client/login$ /web/client/login?manual=1

        @signIn {
          method GET
          path /web/client/login
          not query manual=1
        }
        rewrite @signIn /web/client/oidclogin
      '';
    };
  };
}
