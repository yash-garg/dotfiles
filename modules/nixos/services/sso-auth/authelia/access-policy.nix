{ domain }:
let
  groups = names: map (name: "group:${name}") names;

  bypass = host: resources: {
    domain = "${host}.${domain}";
    policy = "bypass";
    inherit resources;
  };

  oidcPolicy = names: {
    default_policy = "deny";
    rules = [
      {
        policy = "two_factor";
        subject = groups names;
      }
    ];
  };
in
{
  access_control = {
    default_policy = "deny";
    networks = [
      {
        name = "local";
        networks = [ "127.0.0.0/8" ];
      }
    ];
    # Authelia uses the first matching rule. Keep path exceptions before group rules.
    rules = [
      {
        domain = "auth.${domain}";
        policy = "two_factor";
      }
      (bypass "books" [ "^/opds(/.*)?$" ])
      {
        domain = "books.${domain}";
        policy = "two_factor";
        subject = groups [
          "internal"
          "books-users"
        ];
      }
      (bypass "dcim" [ "^/s(/.*)?$" ])
      (bypass "links" [ "^/api(/.*)?$" ])
      (bypass "paperless" [
        "^/api(/.*)?$"
        "^/share(/.*)?$"
      ])
      (bypass "notes" [ "^/api(/.*)?$" ])
      (bypass "rss" [
        "^/fever(/.*)?$"
        "^/v1(/.*)?$"
      ])
      {
        domain = "*.${domain}";
        policy = "two_factor";
        subject = groups [ "internal" ];
      }
    ];
  };

  authorization_policies = {
    internal_two_factor = oidcPolicy [ "internal" ];
    immich_access = oidcPolicy [
      "internal"
      "immich-users"
    ];
    jellyfin_access = oidcPolicy [
      "internal"
      "jellyfin-admins"
      "jellyfin-users"
    ];
    mealie_access = oidcPolicy [
      "internal"
      "mealie-admins"
      "mealie-users"
    ];
  };

  # null uses Authelia's built-in two_factor default for any directory user.
  clientPolicies = {
    actual-budget = "internal_two_factor";
    cloudflare = null;
    forgejo = "internal_two_factor";
    hister = "internal_two_factor";
    immich = "immich_access";
    jellyfin = "jellyfin_access";
    mealie = "mealie_access";
    sftpgo = "internal_two_factor";
    vaultwarden = null;
  };
}
