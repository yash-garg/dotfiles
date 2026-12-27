{ fetchurl, runCommand }:
let
  version = "1.4.1-r1";
  baseUrl = "https://anothadev.github.io/luci-theme-vantage/25.12";

  signingKey = fetchurl {
    url = "https://anothadev.github.io/luci-theme-vantage/vantage-signing.pem";
    sha256 = "sha256-yKbIPutJyiQHky+16VeFd2Eozvh9t1666g/kFx7uIVc=";
  };

  mkPackage =
    {
      name,
      sha256,
      depends,
    }:
    {
      pname = name;
      inherit version;
      name = "${name}-${version}";
      filename = "${name}-${version}.apk";
      file = fetchurl {
        url = "${baseUrl}/${name}-${version}.apk";
        inherit sha256;
      };
      inherit depends;
      provides = [ ];
      type = "real";
    };

  files = runCommand "openwrt-vantage-files" { } ''
    mkdir -p $out/etc/apk/keys $out/etc/apk/repositories.d
    cp ${signingKey} $out/etc/apk/keys/vantage-signing.pem
    chmod 0644 $out/etc/apk/keys/vantage-signing.pem
    cat > $out/etc/apk/repositories.d/customfeeds.list <<'EOF'
    # Vantage LuCI theme feed (signed)
    https://anothadev.github.io/luci-theme-vantage/25.12/packages.adb
    EOF
    chmod 0644 $out/etc/apk/repositories.d/customfeeds.list
  '';
in
{
  packages = [
    "luci-theme-vantage"
    "luci-app-vantage"
  ];

  extraPackages = {
    luci-theme-vantage = mkPackage {
      name = "luci-theme-vantage";
      sha256 = "sha256-6QBVhiSj8L6qTHABnqvkembWQc1ST8ttsBZdgU5wTKI=";
      depends = [
        "libc"
        "luci-base"
      ];
    };
    luci-app-vantage = mkPackage {
      name = "luci-app-vantage";
      sha256 = "sha256-Q+1vqColHxzT35umVOX0pbMDgxuTBLH+XPj+IZQTWVs=";
      depends = [
        "libc"
        "luci-base"
        "rpcd"
        "rpcd-mod-iwinfo"
        "rpcd-mod-ucode"
        "ucode-mod-fs"
        "ucode-mod-nl80211"
        "ucode-mod-rtnl"
        "ucode-mod-ubus"
        "ucode-mod-uci"
      ];
    };
  };

  inherit files;
}
