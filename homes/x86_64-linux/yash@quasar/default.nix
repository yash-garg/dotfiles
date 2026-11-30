{ lib, namespace, ... }:
with lib.${namespace};
{
  ${namespace}.opencode = enabled;

  profiles.${namespace} = {
    neovim = disabled;
    oh-my-posh = enabled;
  };

  shells.${namespace}.bash = enabled;

  home.stateVersion = "26.05";
}
