{
  pkgs,
  lib,
  namespace,
  ...
}:
with lib.${namespace};
{
  ${namespace}.opencode = enabled;

  profiles.${namespace} = {
    neovim = enabled;
    starship = enabled;
  };

  shells.${namespace}.zsh = enabled;

  home.packages = with pkgs; [
    age-plugin-se
    age-plugin-yubikey
    apktool
    nix-output-monitor
    rustup
    scrcpy
  ];

  home.stateVersion = "26.05";
}
