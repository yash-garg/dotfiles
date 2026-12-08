{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (config.${namespace}.services.caddy) domain;
  inherit (lib.${namespace}.ports) changedetection;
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

    ${namespace}.services.caddy.services.watch.upstream = "127.0.0.1:${toString changedetection}";
  };
}
