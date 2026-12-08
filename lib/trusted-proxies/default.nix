let
  networks = [
    "::1/128"
    "10.0.0.0/8"
    "172.16.0.0/12"
    "192.168.0.0/16"
    "100.64.0.0/10" # Tailscale/CGNAT
    "fc00::/7"
    "fd00::/8"
    "fe80::/10"
  ];
  # The app-specific string settings historically trust the full IPv4 loopback range.
  appNetworks = [ "127.0.0.0/8" ] ++ networks;
  list = [ "127.0.0.1/32" ] ++ networks;
in
{
  trustedProxies = {
    inherit list;
    commaSeparated = builtins.concatStringsSep "," appNetworks;
    semicolonSeparated = builtins.concatStringsSep ";" appNetworks;
    spaceSeparated = builtins.concatStringsSep " " list;
  };
}
