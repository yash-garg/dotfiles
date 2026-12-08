{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
let
  inherit (config.${namespace}.services.caddy) domain;
  inherit (lib.${namespace}.ports) changedetection;

  # Wait for Selenium so webdriver watches don't hit a cold 4444.
  waitForWebdriver = pkgs.writeShellScript "changedetection-io-wait-for-webdriver" ''
    url="http://127.0.0.1:${toString config.services.changedetection-io.chromePort}/wd/hub/status"
    while [ "$SECONDS" -lt 300 ]; do
      if ${pkgs.curl}/bin/curl -fsS --max-time 2 "$url" 2>/dev/null \
        | ${pkgs.gnugrep}/bin/grep -q '"ready"[[:space:]]*:[[:space:]]*true'; then
        echo "Selenium webdriver is ready"
        exit 0
      fi
      ${pkgs.coreutils}/bin/sleep 1
    done
    echo "Selenium webdriver not ready after 300s, starting changedetection.io anyway" >&2
    exit 0
  '';
in
{
  options.${namespace}.services.changedetection.enable = lib.mkEnableOption "changedetection.io";

  config = lib.mkIf config.${namespace}.services.changedetection.enable {
    services.changedetection-io = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = changedetection;
      baseURL = "https://watch.${domain}";
      behindProxy = true;
      webDriverSupport = true;
    };

    systemd.services.changedetection-io = {
      wants = [ "docker-changedetection-io-webdriver.service" ];
      after = [ "docker-changedetection-io-webdriver.service" ];
      preStart = "${waitForWebdriver}";
      serviceConfig.TimeoutStartSec = lib.mkForce "330"; # cold image pull
    };

    ${namespace}.services.caddy.services.watch.upstream = "127.0.0.1:${toString changedetection}";
  };
}
