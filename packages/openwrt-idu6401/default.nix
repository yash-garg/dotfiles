{
  lib,
  stdenv,
  fetchurl,
  fetchFromGitHub,
  python3,
  openwrtImagebuilder,
  openwrtImagebuilderPkgs,
  runCommand,
  ...
}:
let
  vantage = import ./features/vantage.nix {
    inherit fetchurl runCommand;
  };

  regulatoryDb = import ./features/regulatory-db.nix {
    inherit fetchFromGitHub python3 runCommand;
  };

  mergeFiles = import ./merge-files.nix {
    inherit lib runCommand;
  };

  files = mergeFiles {
    name = "openwrt-idu6401-files";
    sources = [
      ./files
      vantage.files
      regulatoryDb.files
    ];
    modes = {
      "etc/uci-defaults/99-idu6401" = "0755";
      "usr/bin/net-led.sh" = "0755";
      "etc/init.d/net-led" = "0755";
      "etc/rc.local" = "0755";
      "etc/dropbear/authorized_keys" = "0600";
      "etc/apk/keys/vantage-signing.pem" = "0644";
      "etc/apk/repositories.d/customfeeds.list" = "0644";
      "lib/firmware/regulatory.db" = "0644";
    };
  };

  release = "25.12.7";
  target = "mediatek";
  variant = "filogic";
  profile = "jiorouter_ax6000-jidu6j01";

  profileConfig = (openwrtImagebuilder.lib.profiles {
    pkgs = openwrtImagebuilderPkgs;
    inherit release;
  }).identifyProfile profile;
in
lib.optionalAttrs (stdenv.hostPlatform.system == "x86_64-linux") {
  openwrt-idu6401 = openwrtImagebuilder.lib.build (
    profileConfig
    // {
      packages = [
        "sqm-scripts"
        "luci-app-sqm"
        "tailscale"
        "luci-app-tailscale-community"
        "irqbalance"
        "luci-app-irqbalance"
        "iperf3"
        "speedtest-go"
      ]
      ++ vantage.packages;
      extraPackages = vantage.extraPackages;
      inherit files;
    }
  );
}
