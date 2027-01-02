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
  hostName = "quasar";
in
{
  imports = [
    ./disk-config.nix
    ./hardware-configuration.nix
  ];

  sops.secrets = {
    user-password = {
      sopsFile = lib.dots.get-file "secrets/users/quasar.yaml";
      key = hostName;
      neededForUsers = true;
    };
    server-tsauthkey.sopsFile = lib.dots.get-file "secrets/tailscale.yaml";
    snmp-auth = {
      sopsFile = lib.dots.get-file "secrets/snmp-auth.yaml";
      key = "";
      restartUnits = [ "prometheus-snmp-exporter.service" ];
    };
    frigate-env = {
      sopsFile = lib.dots.get-file "secrets/frigate.env";
      format = "dotenv";
      mode = "0400";
    };
  };

  dots = {
    server = enabled;

    hardware.networking = enabled // {
      inherit hostName;
      ports = [
        22
      ];
    };

    services = {
      asterisk = enabled // {
        domain = "yashgarg.dev";
      };

      arr-stack = enabled // {
        mediaDirs = [
          "/mnt/media/main"
          "/mnt/media/samsung"
        ];
      };

      caddy = enabled // {
        auth = enabled // {
          url = "http://zenith.turtle-lake.ts.net:${toString ports.authelia}";
        };
        requireHybridTLS = true;
        ingressProxies = [ "${homelab.zenith.wanIPv6}/128" ] ++ homelab.zenith.tailnetAddresses;
      };

      calibre-web = enabled // {
        mediaDir = "/mnt/books";
      };

      changedetection = enabled;

      frigate =
        let
          rtspUrl =
            channel:
            "rtsp://{FRIGATE_RTSP_USER}:{FRIGATE_RTSP_PASSWORD}@10.0.30.245:554/cam/realmonitor?channel=${toString channel}&subtype=0";
          mkCamera = name: channel: {
            inherit name;
            value = {
              ffmpeg.inputs = [
                {
                  path = rtspUrl channel;
                  roles = [
                    "record"
                  ];
                }
              ];
              detect = {
                width = 1920;
                height = 1080;
              };
            };
          };
        in
        enabled
        // {
          environmentFile = config.sops.secrets.frigate-env.path;
          settings = {
            detect.enabled = false;
            cameras = builtins.listToAttrs [
              (mkCamera "cam1" 1)
              (mkCamera "cam2" 2)
              (mkCamera "cam3" 3)
              (mkCamera "cam4" 4)
            ];
          };
        };

      immich = enabled // {
        backup = enabled;
        mediaDir = "/mnt/photos";
      };

      loupe = enabled // {
        backup = enabled;
        dir = "/mnt/camera";
      };

      mealie = enabled;

      miniflux = enabled // {
        proxy = enabled;
      };

      monitoring = enabled // {
        alloy = enabled;
        loki = enabled;
        prometheus = enabled;
      };

      nvidia-exporter = enabled;

      paperless = enabled // {
        backup = enabled;
        mediaDir = "/mnt/documents/";
        proxy = enabled;
      };

      postgres = enabled // {
        package = pkgs.postgresql_19;
        backup = enabled // {
          repositoryPath = "postgresql/quasar";
        };
      };

      restic = enabled;

      ripe-probe = enabled;

      sftpgo = enabled // {
        uid = 32011; # stable identity for the NAS ACLs
        extraGroups = [
          "users"
          config.dots.services.arr-stack.group
        ];
        users.yash = "writers";
        shares = {
          books = "/mnt/books";
          camera = "/mnt/camera";
          documents = "/mnt/documents/documents/originals";
          downloads = "/mnt/downloads";
          media = "/mnt/media";
          photos = "/mnt/photos";
          recordings = "/var/spool/asterisk/monitor"; # call recordings, writers only
        };
        readerShares = [
          "books"
          "documents"
          "downloads"
          "media"
          "photos"
        ];
        readOnlyShares = [
          "documents"
          "photos"
          "recordings"
        ];
        # /media is a virtual parent for three separately mounted NFS paths.
        writablePaths = with config.dots.services.sftpgo.shares; [
          books
          camera
          downloads
          "${media}/main/movies"
          "${media}/main/tv"
          "${media}/samsung"
        ];
      };

      ssh = enabled;

      rex.loginServer = {
        enable = true;
        tailscaleServe.enable = true;
        accounts.yash.principals = [ "tailscale:yash-garg@github" ];
      };

      tailscale = enabled // {
        authKeyFile = config.sops.secrets.server-tsauthkey.path;
        ssh = true;
      };
    };

    system.boot = enabled // {
      secure = disabled;
      timeout = 1;
    };

    virtualisation = enabled;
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

  networking.firewall.extraInputRules = ''
    iifname "ens12" ip6 saddr ${homelab.zenith.wanIPv6} ip6 daddr ${homelab.quasar.wanIPv6} tcp dport 443 accept
  '';

  networking.networkmanager.dispatcherScripts = [
    {
      source = pkgs.writeShellScript "quasar-wan-ipv6" ''
        if [ "$1" = "ens12" ] && [ "$2" = "up" ]; then
          ${pkgs.iproute2}/bin/ip -6 addr replace ${homelab.quasar.wanIPv6}/64 dev ens12
          ${pkgs.iproute2}/bin/ip -6 route replace default via fe80::6f4:1cff:fe78:eac4 dev ens12 metric 1024
        fi
      '';
      type = "basic";
    }
  ];

  services.prometheus = {
    exporters.snmp = enabled // {
      configurationPath = ./snmp.yml;
      extraFlags = [ "--config.file=%d/snmp-auth" ];
      listenAddress = "127.0.0.1";
      port = ports.exporters.snmp;
    };

    scrapeConfigs = [
      # Quasar can still alert when the host running Gatus is offline.
      {
        job_name = "zenith-monitor";
        static_configs = [
          { targets = [ "zenith.${config.dots.services.tailscale.tailnet}:${toString ports.prometheus}" ]; }
        ];
        metric_relabel_configs = [
          {
            source_labels = [ "__name__" ];
            regex = "prometheus_config_last_reload_successful";
            action = "keep";
          }
        ];
      }
      {
        job_name = "mikrotik";
        scrape_interval = "30s";
        metrics_path = "/snmp";
        params = {
          module = [
            "mikrotik"
            "if_mib"
          ];
          auth = [ "homelab_v2" ];
        };
        static_configs = [ { targets = [ "10.0.20.1" ]; } ];
        relabel_configs = [
          {
            source_labels = [ "__address__" ];
            target_label = "__param_target";
          }
          {
            source_labels = [ "__param_target" ];
            target_label = "instance";
          }
          {
            target_label = "__address__";
            replacement = "127.0.0.1:${toString ports.exporters.snmp}";
          }
        ];
      }
    ];
  };

  systemd.targets.multi-user.enable = true;

  systemd.services.prometheus-snmp-exporter.serviceConfig.LoadCredential =
    "snmp-auth:${config.sops.secrets.snmp-auth.path}";

  users = {
    mutableUsers = false;
    users.yash = {
      isNormalUser = true;
      hashedPasswordFile = config.sops.secrets.user-password.path;
      extraGroups = [
        "networkmanager"
        "wheel"
      ];
      ignoreShellProgramCheck = true;
    };
  };

  # Nix daemon uses its own bundled curl/OpenSSL which doesn't trust
  # GitHub's newer Sectigo ECC certificate chain. Point it at nixpkgs'
  # cacert so FOD fetches from github.com work.
  systemd.services.nix-daemon.environment.NIX_SSL_CERT_FILE =
    "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";

  system.stateVersion = "26.05";
}
