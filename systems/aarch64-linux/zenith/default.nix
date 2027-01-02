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
  domain = "yashgarg.dev";
  homeDomain = "ipx.ovh";
in
{
  imports = [
    ./disk-config.nix
    ./hardware-configuration.nix
  ];

  sops.secrets = {
    user-password = {
      sopsFile = lib.dots.get-file "secrets/users/zenith.yaml";
      key = config.networking.hostName;
      neededForUsers = true;
    };
    server-tsauthkey.sopsFile = lib.dots.get-file "secrets/tailscale.yaml";
    plausible-secret.sopsFile = lib.dots.get-file "secrets/plausible.yaml";
  };

  boot = {
    loader = {
      systemd-boot = enabled;
      efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot";
      };
    };
  };

  dots = {
    server = enabled;

    hardware.networking = enabled // {
      hostName = "zenith";
      ports = [
        80
        443
        8080
      ];
    };

    services =
      let
        inherit (config.${namespace}.services.tailscale) tailnet;
        nova = "nova.${tailnet}";
        quasar = "quasar.${tailnet}";
        vortex = "vortex.${tailnet}";
        queryCheck = name: base: query: {
          inherit name;
          interval = "1m";
          maxResponseTimeMs = 5000;
          url = base + escapeURL query;
          extraConditions = [
            "[STATUS] == 200"
            "[BODY].status == success"
            "len([BODY].data.result) == 1"
          ];
        };
        prometheusQuery = host: "http://${host}:${toString ports.prometheus}/api/v1/query?query=";
        postgresCheck =
          host: group:
          (queryCheck "PostgreSQL" (prometheusQuery host)
            ''(pg_up{job="postgres_exporter"} == 1) and on (job, instance) (up{job="postgres_exporter"} == 1)''
          )
          // {
            inherit group;
          };
        monitoringChecks =
          host: group:
          mapAttrs'
            (
              key: check:
              nameValuePair "${key}-${toLower group}" (
                {
                  inherit group;
                  interval = "1m";
                  maxResponseTimeMs = 5000;
                }
                // check
              )
            )
            {
              prometheus = {
                name = "Prometheus";
                url = "http://${host}:${toString ports.prometheus}/-/ready";
              };
              alloy = {
                name = "Alloy";
                url = "http://${host}:${toString ports.alloy}/-/healthy";
              };
              loki =
                queryCheck "Loki" "http://${host}:${toString ports.loki}/loki/api/v1/query?query="
                  ''sum(count_over_time({job="journal", unit="monitoring-heartbeat.service"} |= "journal heartbeat" [15m])) > 0'';
              alertmanager =
                queryCheck "Alert Delivery" (prometheusQuery host)
                  ''(up{alias="alertmanager"} == 1) and on () (prometheus_notifications_alertmanagers_discovered > 0) unless on () (sum(increase(alertmanager_notifications_failed_total{integration="pushover"}[10m])) > 0)'';
            };
        withMonitoringChecks =
          endpoints:
          endpoints
          // monitoringChecks "localhost" "Zenith"
          // monitoringChecks quasar "Quasar"
          // monitoringChecks vortex "Vortex";
      in
      {
        actual-budget = enabled // {
          backup = enabled;
          domain = homeDomain;
        };

        caddy = enabled // {
          domain = homeDomain;
          requireHybridTLS = true;
          auth = enabled;
          internal = enabled;
          services = {
            home = {
              domain = homeDomain;
              upstream = "http://homeassistant.${config.${namespace}.services.tailscale.tailnet}:8123";
            };
            unraid = {
              domain = homeDomain;
              upstream = "https://${nova}";
            };
          };
          servers = {
            zenith = {
              address = "http://localhost:${toString ports.caddy}";
              hosts = [
                "cache.${homeDomain}"
                "money.${homeDomain}"
                "git.${homeDomain}"
                "links.${homeDomain}"
                "grafana.${homeDomain}"
                "auth.${homeDomain}"
                "users.${homeDomain}"
                "home.${homeDomain}"
                "notes.${homeDomain}"
                "unraid.${homeDomain}"
                "status.${domain}"
                "analytics.${domain}"
                "search.${homeDomain}"
              ];
            };
            quasar = {
              address = "https://[${homelab.quasar.wanIPv6}]:443";
              fallback = "https://${quasar}:443";
              hosts = [
                "photos.${homeDomain}"
                "dcim.${homeDomain}"
                "books.${homeDomain}"
                "meals.${homeDomain}"
                "rss.${homeDomain}"
                "watch.${homeDomain}"
                "paperless.${homeDomain}"
                "stream.${homeDomain}"
                "qbit.${homeDomain}"
                "radarr.${homeDomain}"
                "sonarr.${homeDomain}"
                "prowlarr.${homeDomain}"
                "bazarr.${homeDomain}"
                "nvr.${homeDomain}"
              ];
            };
            sftpgo = {
              address = "https://${quasar}:443";
              hosts = [ "fs.${homeDomain}" ];
              # Large uploads can stream for minutes before the first response.
              readTimeout = "0";
            };
            vortex = {
              address = "https://${vortex}:443";
              hosts = [ "map.${homeDomain}" ];
            };
          };
        };

        forgejo = enabled // {
          domain = homeDomain;
        };

        gatus = enabled // {
          inherit domain;
          endpoints = withMonitoringChecks {
            actual-budget = {
              name = "Actual Budget";
              group = "Zenith";
              url = "http://localhost:${toString ports.actual-budget}";
            };
            authelia = {
              name = "Authelia";
              group = "Zenith";
              url = "http://localhost:${toString ports.authelia}";
            };
            bazarr = {
              name = "Bazarr";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.bazarr}";
            };
            calibre-web = {
              name = "Calibre Web";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.calibre}";
            };
            changedetection =
              (queryCheck "ChangeDetection" (prometheusQuery quasar)
                ''node_systemd_unit_state{alias="node-exporter",name="changedetection-io.service",state="active"} == 1''
              )
              // {
                group = "Quasar";
              };
            forgejo = {
              name = "Forgejo";
              group = "Zenith";
              url = "http://localhost:${toString ports.forgejo}/api/healthz";
            };
            grafana = {
              name = "Grafana";
              group = "Zenith";
              url = "http://localhost:${toString ports.grafana}/api/health";
            };
            hister = {
              name = "Hister";
              group = "Zenith";
              url = "http://localhost:${toString ports.hister}";
            };
            home-assistant = {
              name = "Home Assistant";
              group = "Quasar";
              url = "http://homeassistant.${tailnet}:8123";
            };
            immich = {
              name = "Immich";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.immich.webui}";
            };
            jellyfin = {
              name = "Jellyfin";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.jellyfin}";
            };
            linkding = {
              name = "Linkding";
              group = "Zenith";
              url = "http://localhost:${toString ports.linkding}";
            };
            lldap = {
              name = "LLDAP";
              group = "Zenith";
              url = "http://localhost:${toString ports.lldap}";
            };
            loupe =
              (queryCheck "Loupe" (prometheusQuery quasar)
                ''node_systemd_unit_state{alias="node-exporter",name="loupe.service",state="active"} == 1''
              )
              // {
                group = "Quasar";
              };
            redis-authelia = {
              name = "Redis";
              group = "Zenith";
              url = "tcp://localhost:${toString ports.redis.authelia}";
            };
            mealie = {
              name = "Mealie";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.mealie}";
            };
            miniflux = {
              name = "Miniflux";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.miniflux}";
            };
            minecraft-server = {
              name = "Minecraft Server";
              group = "Vortex";
              url = "tcp://${vortex}:${toString ports.minecraft}";
            };
            minecraft-map = {
              name = "Minecraft Map";
              group = "Vortex";
              url = "http://${vortex}:${toString ports.caddy}/healthz/map";
            };
            paperless = {
              name = "Paperless NGX";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.paperless-ngx}";
            };
            postgres-primary = postgresCheck "localhost" "Zenith";
            postgres-secondary = postgresCheck quasar "Quasar";
            caddy = {
              name = "Caddy";
              group = "Quasar";
              url = "tcp://${quasar}:443";
            };
            quasar-wan-ipv6 = {
              name = "WAN IPv6";
              group = "Quasar";
              url = "tcp://[${homelab.quasar.wanIPv6}]:443";
            };
            prowlarr = {
              name = "Prowlarr";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.prowlarr}";
            };
            qbittorrent = {
              name = "qBittorrent";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.qbittorrent.webui}";
            };
            radarr = {
              name = "Radarr";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.radarr}";
            };
            sftpgo = {
              name = "SFTPGo";
              group = "Quasar";
              url = "https://fs.${homeDomain}/healthz";
              maxResponseTimeMs = 5000;
              extraConditions = [
                "[STATUS] == 200"
                "[BODY] == ok"
                "[CERTIFICATE_EXPIRATION] > 168h"
              ];
            };
            sonarr = {
              name = "Sonarr";
              group = "Quasar";
              url = "http://${quasar}:${toString ports.sonarr}";
            };
            umami = {
              name = "Umami";
              group = "Zenith";
              url = "http://localhost:${toString ports.umami}";
            };
            unraid = {
              name = "Unraid";
              group = "Quasar";
              url = "http://${nova}";
            };
            vaultwarden = {
              name = "Vaultwarden";
              group = "Zenith";
              url = "http://localhost:${toString ports.vaultwarden}";
            };

            caddy-zenith = {
              name = "Caddy";
              group = "Zenith";
              url = "tcp://localhost:443";
            };
          };
        };

        hister = enabled // {
          domain = homeDomain;
        };

        linkding = enabled // {
          proxy = enabled // {
            domain = homeDomain;
          };
        };

        monitoring = enabled // {
          domain = homeDomain;
          alloy = enabled;
          grafana = enabled // {
            remoteDatasources = [
              {
                name = "quasar";
                ip = "100.93.8.41";
                prometheus = true;
                loki = true;
              }
              {
                name = "vortex";
                ip = "100.65.244.114";
                prometheus = true;
                loki = true;
              }
            ];
          };
          loki = enabled;
          prometheus = enabled;
        };

        postgres = enabled // {
          package = pkgs.postgresql_19;
          backup = enabled;
        };

        restic = enabled;

        ssh = enabled;

        sso = enabled // {
          domain = homeDomain;
        };

        rex.loginServer = {
          enable = true;
          tailscaleServe.enable = true;
          accounts.yash.principals = [ "tailscale:yash-garg@github" ];
        };

        tailscale = enabled // {
          authKeyFile = config.sops.secrets.server-tsauthkey.path;
          ssh = true;
        };

        umami = enabled // {
          appSecretFile = config.sops.secrets.plausible-secret.path;
          baseUrl = domain;
        };

        vaultwarden = enabled // {
          domain = homeDomain;
          backup = enabled;
          smtp = enabled // {
            host = "smtp.mx.cloudflare.net";
            port = 465;
            security = "force_tls";
            username = "api_token";
            from = "admin@yashgarg.dev";
            fromName = "Vaultwarden Admin";
          };
        };
      };

    virtualisation = enabled;
  };

  # Grafana first provisioned these with prune = false.
  services.grafana.provision.datasources.settings.deleteDatasources = [
    {
      name = "Prometheus (ares)";
      orgId = 1;
    }
    {
      name = "Loki (ares)";
      orgId = 1;
    }
  ];

  users.users.yash = {
    isNormalUser = true;
    hashedPasswordFile = config.sops.secrets.user-password.path;
    shell = pkgs.zsh;
    ignoreShellProgramCheck = true;
    extraGroups = [ "wheel" ];
  };

  # Enable passwordless sudo.
  security.sudo.extraRules = [
    {
      users = [ "yash" ];
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # Disable autologin.
  services.getty.autologinUser = null;

  systemd.targets.multi-user.enable = true;

  system.stateVersion = "26.05";
}
