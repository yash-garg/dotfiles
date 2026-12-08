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
  cfg = config.${namespace}.services.monitoring;
  localHost = {
    name = config.networking.hostName;
    ip = "127.0.0.1";
    prometheus = cfg.prometheus.enable;
    loki = cfg.loki.enable;
  };
  hosts = [ localHost ] ++ cfg.grafana.remoteDatasources;
  datasource =
    host: type:
    let
      isProm = type == "prometheus";
      service = if isProm then "Prometheus" else "Loki";
      name = "${service} (${host.name})";
    in
    {
      inherit type name;
      # Match Grafana's safeUIDFromName so existing dashboard links still resolve.
      uid = "P" + toUpper (builtins.substring 0 16 (builtins.hashString "sha256" name));
      access = "proxy";
      url = "http://${host.ip}:${toString (if isProm then cfg.prometheus.port else cfg.loki.port)}";
    }
    // optionalAttrs isProm {
      isDefault = host.name == localHost.name;
      jsonData.timeInterval = "1m";
    };
  datasourcesFor =
    host:
    optional host.prometheus (datasource host "prometheus")
    ++ optional host.loki (datasource host "loki");
in
{
  options.${namespace}.services.monitoring = {
    enable = mkEnableOption "Monitoring and Alerting System";
    domain = mkOpt types.str "ipx.ovh" "Domain name for monitoring";
    alloy = {
      enable = mkEnableOption "Enable alloy";
      port = mkOpt types.int ports.alloy "Port for the alloy server";
    };
    grafana = {
      enable = mkEnableOption "Enable grafana";
      port = mkOpt types.int ports.grafana "Port for the grafana server";
      remoteDatasources = mkOpt (types.listOf (
        types.submodule {
          options = {
            name = mkOpt types.str "Unraid" "Name of the remote host";
            ip = mkOpt types.str "" "IP address of the remote host";
            prometheus = mkBoolOpt true "Enable Prometheus datasource for this host";
            loki = mkBoolOpt true "Enable Loki datasource for this host";
          };
        }
      )) [ ] "List of remote datasources to configure";
    };
    loki = {
      enable = mkEnableOption "Enable loki";
      port = mkOpt types.int ports.loki "Port for the loki server";
    };
    prometheus = {
      enable = mkEnableOption "Enable prometheus";
      port = mkOpt types.int ports.prometheus "Port for the prometheus server";
    };
  };

  config = mkIf cfg.enable {
    # At the end of input-allow, packets have missed the host's accept rules.
    # Log a bounded sample, then let the normal firewall verdict take effect.
    networking.firewall.extraInputRules =
      mkIf (cfg.alloy.enable && cfg.loki.enable && config.networking.nftables.enable)
        (mkAfter ''
          meta pkttype host tcp flags syn / fin,syn,rst,ack limit rate 3/second burst 10 packets log prefix "host firewall refused: " level info
          meta pkttype host meta l4proto udp limit rate 3/second burst 10 packets log prefix "host firewall refused: " level info
        '');

    services.openssh.settings.LogLevel = mkIf (
      cfg.alloy.enable && cfg.loki.enable && config.services.openssh.enable
    ) (mkDefault "VERBOSE");

    sops.secrets = mkMerge [
      {
        alertmanager-ntfy = {
          sopsFile = lib.dots.get-file "secrets/alertmanager.yaml";
          key = "ntfy-settings";
        };
      }
      (mkIf cfg.grafana.enable {
        grafana-env = {
          sopsFile = lib.dots.get-file "secrets/grafana.env";
          format = "dotenv";
        };
      })
    ];

    services = {
      alloy = mkIf cfg.alloy.enable {
        inherit (cfg.alloy) enable;
        extraFlags = [
          "--server.http.listen-addr=0.0.0.0:${toString cfg.alloy.port}"
          "--disable-reporting"
        ];
      };

      grafana = mkIf cfg.grafana.enable {
        inherit (cfg.grafana) enable;
        provision = enabled // {
          dashboards.settings.providers = [
            {
              name = "Homelab";
              folder = "Homelab";
              type = "file";
              allowUiUpdates = true;
              options.path = ./dashboards;
            }
          ];
          datasources.settings.datasources = concatMap datasourcesFor hosts;
        };
        settings =
          let
            ssoEnabled = config.${namespace}.services.sso.enable;
          in
          {
            auth.disable_login_form = ssoEnabled;
            "auth.proxy" = {
              enabled = ssoEnabled;
              header_name = "Remote-User";
              auto_sign_up = true;
              role_attribute_path = "contains(groups[*], 'grafana-admin') && 'Admin' || contains(groups[*], 'grafana-editor') && 'Editor' || 'Viewer'";
            };
            "auth.generic_oauth" = {
              enabled = false;
              name = "Authelia";
              icon = "signin";
              scopes = "openid,email,profile,groups";
              empty_scopes = false;
              auth_url = "https://auth.${cfg.domain}/api/oidc/authorization";
              token_url = "https://auth.${cfg.domain}/api/oidc/token";
              api_url = "https://auth.${cfg.domain}/api/oidc/userinfo";
              login_attribute_path = "preferred_username";
              groups_attribute_path = "groups";
              name_attribute_path = "name";
              use_pkce = true;
              auto_login = false;
              role_attribute_path = "contains(groups[*], 'grafana-admin') && 'Admin' || contains(groups[*], 'grafana-editor') && 'Editor' || 'Viewer'";
            };
            analytics.feedback_links_enabled = false;
            security.secret_key = "X7cW8MFm853Smm9H6hRm";
            server = {
              inherit (cfg) domain;
              root_url = "https://grafana.${cfg.domain}";
              http_addr = "127.0.0.1";
              http_port = cfg.grafana.port;
            };
          };
      };

      loki = mkIf cfg.loki.enable {
        inherit (cfg.loki) enable;
        configuration =
          let
            inherit (config.services.loki) dataDir;
          in
          {
            analytics.reporting_enabled = false;
            auth_enabled = false;
            server = {
              http_listen_port = cfg.loki.port;
              grpc_listen_port = 0;
              log_level = "warn";
            };
            memberlist = {
              abort_if_cluster_join_fails = false;
              bind_addr = [ "127.0.0.1" ];
              bind_port = 0;
            };
            common = {
              replication_factor = 1;
              path_prefix = dataDir;
              ring = {
                instance_addr = "127.0.0.1";
                kvstore.store = "inmemory";
              };
            };
            ingester = {
              lifecycler = {
                address = "127.0.0.1";
                ring = {
                  kvstore.store = "inmemory";
                  replication_factor = 1;
                };
                final_sleep = "0s";
              };
              chunk_idle_period = "5m";
              chunk_retain_period = "30s";
            };
            limits_config = {
              reject_old_samples = true;
              reject_old_samples_max_age = "168h";
              retention_period = "30d";
            };
            compactor = {
              working_directory = "${dataDir}/compactor";
              compaction_interval = "10m";
              retention_enabled = true;
              retention_delete_delay = "2h";
              retention_delete_worker_count = 150;
              delete_request_store = "filesystem";
            };
            query_scheduler.max_outstanding_requests_per_tenant = 2048;
            ruler.alertmanager_url = "http://127.0.0.1:${toString config.services.prometheus.alertmanager.port}";
            storage_config.filesystem.directory = "${dataDir}/chunks";
            schema_config = {
              configs = [
                {
                  from = "2024-04-01";
                  store = "tsdb";
                  object_store = "filesystem";
                  schema = "v13";
                  index = {
                    prefix = "index_";
                    period = "24h";
                  };
                }
              ];
            };
          };
      };

      prometheus = enabled // {
        inherit (cfg.prometheus) enable port;
        globalConfig.external_labels.host = config.networking.hostName;
        ruleFiles = [ ./alerts.yml ];

        alertmanager = enabled // {
          port = ports.alertmanager;
          listenAddress = "127.0.0.1";
          extraFlags = [ "--cluster.listen-address=" ];
          configuration = {
            route = {
              receiver = "ntfy";
              group_by = [
                "host"
                "alertname"
              ];
              group_wait = "30s";
              group_interval = "5m";
              repeat_interval = "4h";
            };
            receivers = [
              {
                name = "ntfy";
                webhook_configs = [
                  {
                    url = "http://127.0.0.1:${toString ports.alertmanager-ntfy}/hook";
                    send_resolved = true;
                  }
                ];
              }
            ];
          };
        };
        alertmanagers = [
          {
            scheme = "http";
            static_configs = [
              { targets = [ "127.0.0.1:${toString config.services.prometheus.alertmanager.port}" ]; }
            ];
          }
        ];
        alertmanager-ntfy = enabled // {
          extraConfigFiles = [ config.sops.secrets.alertmanager-ntfy.path ];
          settings = {
            http.addr = "127.0.0.1:${toString ports.alertmanager-ntfy}";
            ntfy = {
              baseurl = "https://ntfy.sh";
              notification.topic = "";
            };
          };
        };
        exporters = {
          node = enabled // {
            enabledCollectors = [ "systemd" ];
            listenAddress = "127.0.0.1";
            port = ports.exporters.node;
          };
          systemd = enabled // {
            listenAddress = "127.0.0.1";
            port = ports.exporters.systemd;
          };
        };
        scrapeConfigs = [
          {
            job_name = config.networking.hostName;
            static_configs = [
              {
                targets = [ "127.0.0.1:${toString config.services.prometheus.alertmanager.port}" ];
                labels.alias = "alertmanager";
              }
              {
                targets = [ "127.0.0.1:${toString config.services.prometheus.port}" ];
                labels.alias = "prometheus";
              }
              {
                targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.node.port}" ];
                labels.alias = "node-exporter";
              }
              {
                targets = [ "127.0.0.1:${toString config.services.prometheus.exporters.systemd.port}" ];
                labels.alias = "systemd";
              }
            ]
            ++ optional cfg.alloy.enable {
              targets = [ "127.0.0.1:${toString cfg.alloy.port}" ];
              labels.alias = "alloy";
            }
            ++ optional cfg.grafana.enable {
              targets = [ "127.0.0.1:${toString cfg.grafana.port}" ];
              labels.alias = "grafana";
            }
            ++ optional cfg.loki.enable {
              targets = [ "127.0.0.1:${toString cfg.loki.port}" ];
              labels.alias = "loki";
            };
          }
        ];
      };

    };

    dots.services.caddy.services.grafana = mkIf cfg.grafana.enable {
      inherit (cfg) domain;
      upstream = "localhost:${toString cfg.grafana.port}";
    };

    environment.etc."alloy/config.alloy" = mkIf cfg.alloy.enable {
      source = pkgs.replaceVars ./config.alloy { lokiPort = toString cfg.loki.port; };
    };

    # Gatus looks for this exact journal entry through each host's Loki query API.
    systemd.services.monitoring-heartbeat = mkIf (cfg.alloy.enable && cfg.loki.enable) {
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        ExecStart = "${pkgs.coreutils}/bin/echo journal heartbeat";
        StandardOutput = "journal";
      };
    };
    systemd.timers.monitoring-heartbeat = mkIf (cfg.alloy.enable && cfg.loki.enable) {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1m";
        OnUnitActiveSec = "5m";
      };
    };

    systemd.services.grafana.serviceConfig = mkIf cfg.grafana.enable {
      EnvironmentFile = [ config.sops.secrets.grafana-env.path ];
    };

    systemd.services.prometheus = mkIf config.${namespace}.services.chrony.enable {
      after = [
        "network.target"
        "chronyd.service"
      ];
      requires = [ "chronyd.service" ];
    };
  };
}
