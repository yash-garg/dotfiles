{
  lib,
  config,
  namespace,
  ...
}:
with lib;
with lib.${namespace};
let
  inherit (config.${namespace}.services.authelia) domain;
  base_dn = "dc=${concatStringsSep ",dc=" (splitString "." domain)}";
in
{
  default_2fa_method = "webauthn";
  theme = "auto";

  access_control = {
    default_policy = "deny";
    networks = [
      {
        name = "local";
        networks = [
          "127.0.0.0/8"
        ];
      }
    ];
    rules = [
      {
        domain = "auth.${domain}";
        policy = "two_factor";
      }
      {
        domain = "books.${domain}";
        policy = "bypass";
        resources = [ "^/opds(/.*)?$" ];
      }
      {
        domain = "books.${domain}";
        policy = "two_factor";
        subject = [
          "group:internal"
          "group:books-users"
        ];
      }
      {
        domain = "links.${domain}";
        policy = "bypass";
        resources = [ "^/api(/.*)?$" ];
      }
      {
        domain = "paperless.${domain}";
        policy = "bypass";
        resources = [
          "^/api(/.*)?$"
          "^/share(/.*)?$"
        ];
      }
      {
        domain = "notes.${domain}";
        policy = "bypass";
        resources = [ "^/api(/.*)?$" ];
      }
      {
        domain = "rss.${domain}";
        policy = "bypass";
        resources = [
          "^/fever(/.*)?$"
          "^/v1(/.*)?$"
        ];
      }
      {
        domain = "*.${domain}";
        policy = "two_factor";
        subject = [ "group:internal" ];
      }
    ];
  };

  authentication_backend =
    let
      lldapEnabled = config.${namespace}.services.lldap.enable;
    in
    {
      password_reset.disable = false;
      refresh_interval = "5m";
      file = mkIf (!lldapEnabled) {
        inherit (config.sops.secrets.user-settings) path;
        password = {
          algorithm = "argon2id";
          iterations = 1;
          key_length = 32;
          salt_length = 16;
          memory = 1024;
          parallelism = 8;
        };
      };
      ldap = mkIf lldapEnabled {
        inherit base_dn;
        address = "ldap://localhost:3890";
        users_filter = "(&({username_attribute}={input})(objectClass=person))";
        groups_filter = "(member={dn})";
        user = "uid=admin,ou=people,${base_dn}";
      };
    };

  identity_providers = {
    oidc = {
      enable_client_debug_messages = false;
      enforce_pkce = "public_clients_only";
      lifespans = {
        access_token = "1h";
        authorize_code = "1m";
        id_token = "1h";
        refresh_token = "30d";
      };
      cors = {
        endpoints = [
          "authorization"
          "token"
          "revocation"
          "introspection"
          "userinfo"
        ];
        allowed_origins = [ "https://auth.${domain}" ];
        allowed_origins_from_client_redirect_uris = true;
      };
      claims_policies = {
        default.id_token = [
          "email"
          "email_verified"
          "alt_emails"
          "preferred_username"
          "name"
        ];
        grafana.id_token = [
          "email"
          "name"
          "groups"
          "preferred_username"
        ];
      };
      authorization_policies = {
        internal_two_factor = {
          default_policy = "deny";
          rules = [
            {
              policy = "two_factor";
              subject = [ "group:internal" ];
            }
          ];
        };
        mealie_access = {
          default_policy = "deny";
          rules = [
            {
              policy = "two_factor";
              subject = [
                "group:internal"
                "group:mealie-admins"
                "group:mealie-users"
              ];
            }
          ];
        };
        immich_access = {
          default_policy = "deny";
          rules = [
            {
              policy = "two_factor";
              subject = [
                "group:internal"
                "group:immich-users"
              ];
            }
          ];
        };
        jellyfin_access = {
          default_policy = "deny";
          rules = [
            {
              policy = "two_factor";
              subject = [
                "group:internal"
                "group:jellyfin-admins"
                "group:jellyfin-users"
              ];
            }
          ];
        };
      };
      clients = [
        {
          client_id = "actual-budget";
          client_name = "Actual Budget";
          client_secret = "$pbkdf2-sha512$310000$iWomIaFYWHHBwj3ILVzL.Q$l9rRfes89uaXIGQnSZqtlLsAa8zMkjHWvUL39mnjHXBq.bokav5Z.dc3.mcUZxkW.5M64InDQZ5eg/81HWlETA";
          public = false;
          authorization_policy = "internal_two_factor";
          grant_types = [
            "authorization_code"
          ];
          redirect_uris = [
            "https://budget.${domain}/openid/callback"
            "https://money.${domain}/openid/callback"
          ];
          scopes = [
            "openid"
            "profile"
            "groups"
            "email"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_basic";
        }
        {
          client_id = "cloudflare";
          client_name = "Cloudflare Access";
          client_secret = "$pbkdf2-sha512$310000$0OVYTmffbZnm5QLF/aPQIA$AaOM/qZFPwy.f4sQSQW.NOsm302CovCx3osVs/C8bfTEOt1tpbsf.lSZqBCY97JBG5PAr/IuIJg2RS2rz/PT7g";
          public = false;
          claims_policy = "default";
          consent_mode = "pre-configured";
          pre_configured_consent_duration = "6M";
          redirect_uris = [
            "https://yashg.cloudflareaccess.com/cdn-cgi/access/callback"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
          ];
          userinfo_signed_response_alg = "RS256";
          token_endpoint_auth_method = "client_secret_basic";
        }
        {
          client_id = "forgejo";
          client_name = "Forgejo";
          client_secret = "$pbkdf2-sha512$310000$jZCkAHO4SX26j3DUiyRpfw$kbL7tPjDrbLK4YtFt7kLLKl2LfWoWghrp8bJFCfmKGCgKa2RXUiu1B2C/Tx19Xfn38J7z/ToB0ckgvp15CY99A";
          public = false;
          authorization_policy = "internal_two_factor";
          grant_types = [
            "authorization_code"
          ];
          redirect_uris = [
            "https://git.${domain}/user/oauth2/authelia/callback"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_basic";
        }
        {
          client_id = "immich";
          client_name = "Immich";
          client_secret = "$pbkdf2-sha512$310000$we2.VRlN/pvtnZoUt0.kpw$qRAAKL..H4GnzEzMiMH.MPoXLy0IB3BslhB2.0gTVK99cuAyQEOsNNQ052huyqgpwdpTHVfaU68CmUzC.gnLGg";
          public = false;
          authorization_policy = "immich_access";
          redirect_uris = [
            "https://photos.${domain}/auth/login"
            "https://photos.${domain}/user-settings"
            "https://photos.home.${domain}/auth/login"
            "https://photos.home.${domain}/user-settings"
            "app.immich:///oauth-callback"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_post";
        }
        {
          client_id = "hister";
          client_name = "Hister";
          client_secret = "$pbkdf2-sha512$310000$fN5dX9GMK8Y/3t/NIiQMLg$qcerv.R.qx6P5M0MyKpyKpqe8UoWpa1dyOr6Ky3cZYO5tRKOU.5DEiujR/DQjtOsHzvbbuUOa5H0o.vVkDOJsg";
          public = false;
          authorization_policy = "internal_two_factor";
          require_pkce = false;
          grant_types = [ "authorization_code" ];
          redirect_uris = [
            "https://search.${domain}/api/oauth/callback?provider=oidc"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_post";
        }
        {
          client_id = "jellyfin";
          client_name = "Jellyfin";
          client_secret = "$pbkdf2-sha512$310000$6MaPLvchHznyIyOpGM0pjw$wIBCSHF5R57zG9DtXyDn65jhPpkBL63/4PXh.MSYbiRxln.jg65OAF.E.cluk9ljSayfy1GemMYMAZG82JcwFg";
          public = false;
          authorization_policy = "jellyfin_access";
          redirect_uris = [
            "https://stream.${domain}/sso/OID/redirect/authelia"
            "https://jf.home.${domain}/sso/OID/redirect/authelia"
          ];
          scopes = [
            "openid"
            "profile"
            "groups"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_post";
        }
        {
          client_id = "vaultwarden";
          client_name = "Vaultwarden";
          client_secret = "$pbkdf2-sha512$310000$HRXDjiBb5D0JmS0AgD8dSA$wQt2nwSwKjtW3o6a5PtkvVilo//AyAuDh2ncMpyeiBSZlUBDZswQ79x.9MoHWK6uJmcVsRQxZu4icTomW2tceQ";
          public = false;
          consent_mode = "pre-configured";
          pre_configured_consent_duration = "6M";
          require_pkce = true;
          pkce_challenge_method = "S256";
          redirect_uris = [
            "https://pass.${domain}/identity/connect/oidc-signin"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
            "offline_access"
          ];
          response_types = [ "code" ];
          grant_types = [
            "authorization_code"
            "refresh_token"
          ];
          access_token_signed_response_alg = "none";
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_basic";
        }
        {
          client_id = "mealie";
          client_name = "Mealie";
          client_secret = "$pbkdf2-sha512$310000$2134vs5nM5P6LhYDJEGIKg$kJ4ddV127kSLE7FcVHReV/mZ9d6rjT.mntrKqoh.8WndDhoCLf3laThkNbvYnQKGu6wo3FNNuGMkmD0tNP8Xsg";
          public = false;
          authorization_policy = "mealie_access";
          grant_types = [ "authorization_code" ];
          redirect_uris = [
            "https://meals.${domain}/login"
            "https://meals.home.${domain}/login"
          ];
          scopes = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
          userinfo_signed_response_alg = "none";
          token_endpoint_auth_method = "client_secret_basic";
        }
      ];
    };
  };

  log = {
    level = "debug";
    format = "json";
    keep_stdout = true;
  };

  ntp = {
    address = "time.cloudflare.com:123";
    disable_startup_check = false;
    disable_failure = true;
    version = 4;
    max_desync = "3s";
  };

  regulation = {
    max_retries = "5";
    find_time = "2m";
    ban_time = "5m";
  };

  storage.postgres = {
    address = "unix:///run/postgresql";
    database = "authelia-main";
    username = "authelia-main";
    password = "authelia-main";
  };

  server = {
    address = "tcp://:${toString ports.authelia}/";
    asset_path = builtins.path {
      path = ./assets;
      name = "authelia-assets";
    };
    disable_healthcheck = true;
    endpoints.authz.forward-auth.implementation = "ForwardAuth";
  };

  session = {
    redis.host = "/run/redis-authelia/redis.sock";
    cookies = [
      {
        inherit domain;
        authelia_url = "https://auth.${domain}";
        default_redirection_url = "https://${domain}/";
      }
    ];
  };

  telemetry.metrics = {
    enabled = true;
    address = "tcp://:${toString ports.exporters.authelia}/metrics";
  };

  totp = {
    disable = false;
    issuer = domain;
    disable_reuse_security_policy = true;
  };

  webauthn = {
    disable = false;
    enable_passkey_login = true;
    display_name = "Authelia";
    # "none" avoids Firefox attestation bugs
    attestation_conveyance_preference = "none";
    timeout = "2m";
    selection_criteria = {
      # Required for passkey discoverable-credential flow
      discoverability = "required";
      user_verification = "preferred";
    };
    # Passkey UV (user-verification) satisfies two_factor policy —
    # so WebAuthn alone is sufficient; TOTP is only needed after a plain password login.
    experimental_enable_passkey_uv_two_factors = true;
    # Allow existing credentials to be upgraded to passkeys
    experimental_enable_passkey_upgrade = true;
  };
}
