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
  hostName = "vortex";
  tailnetHost = "${hostName}.${config.dots.services.tailscale.tailnet}";
in
{
  imports = [
    ./disk-config.nix
    ./hardware-configuration.nix
  ];

  sops.secrets = {
    user-password = {
      sopsFile = lib.dots.get-file "secrets/users/vortex.yaml";
      key = hostName;
      neededForUsers = true;
    };
    server-tsauthkey.sopsFile = lib.dots.get-file "secrets/tailscale.yaml";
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
      inherit hostName;
    };

    services = {
      caddy = enabled // {
        auth = enabled // {
          url = "http://zenith.turtle-lake.ts.net:${toString ports.authelia}";
        };
        internal = enabled;
        requireHybridTLS = true;
        ingressProxies = homelab.zenith.tailnetAddresses;
      };

      minecraft-server = enabled // {
        backup = enabled;
        proxy = enabled;
      };

      monitoring = enabled // {
        alloy = enabled;
        loki = enabled;
        prometheus = enabled;
      };

      restic = enabled;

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

    virtualisation = enabled;
  };

  # Gatus only needs the map's HTTP status over Tailscale.
  services.caddy.extraConfig = ''
    http://${tailnetHost}:${toString ports.caddy} {
      @mapCheck {
        method GET
        path /healthz/map
        remote_ip 100.64.0.0/10 fd7a:115c:a1e0::/48
      }
      route {
        reverse_proxy @mapCheck 127.0.0.1:${toString ports.pl3xmap} {
          rewrite /
          handle_response {
            respond "" {rp.status_code}
          }
        }
        respond 404
      }
    }
  '';

  users.users.yash = {
    isNormalUser = true;
    hashedPasswordFile = config.sops.secrets.user-password.path;
    shell = pkgs.zsh;
    ignoreShellProgramCheck = true;
    extraGroups = [ "wheel" ];
  };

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

  services.getty.autologinUser = null;

  systemd.targets.multi-user.enable = true;

  system.stateVersion = "26.05";
}
