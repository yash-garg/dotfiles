{
  lib,
  namespace,
  pkgs,
  ...
}:
with lib;
with lib.${namespace};
{
  imports = [ ../common.nix ];

  home.packages = [ pkgs.age-plugin-se ];

  programs.ssh.settings = {
    "github.com".IdentityFile = mkForce null;
  };
}
