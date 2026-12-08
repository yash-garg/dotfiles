{ config, lib, ... }:
let
  inherit (config.dots.services) gatus monitoring;
in
{
  sops.secrets.pushover-env = lib.mkIf (gatus.enable || monitoring.enable) {
    sopsFile = lib.dots.get-file "secrets/pushover.env";
    format = "dotenv";
    restartUnits =
      lib.optional gatus.enable "gatus.service" ++ lib.optional monitoring.enable "alertmanager.service";
  };

  sops.age = {
    # Decrypt through the SSH host key below. With no keyFile, generateKey
    # invokes age-keygen with an empty output path and prints an unused private key.
    generateKey = false;
    sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  };
}
