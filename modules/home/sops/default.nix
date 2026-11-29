{ config, lib, ... }:
{
  # Age key used by the home-manager sops module to decrypt secrets at activation.
  # Override sops.age.keyFile in your home config if the key lives elsewhere.
  sops.age.keyFile = lib.mkDefault "${config.home.homeDirectory}/.config/sops/age/keys.txt";
}
