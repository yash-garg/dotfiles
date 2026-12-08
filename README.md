# Hosts

A list of all hosts currently in use by me.

- `astra`: MacBook Pro 14" with M4 Pro chip & 24GB RAM.
- `aurora`: MacBook Pro 16" with M4 Pro chip & 48GB RAM.
- `orion`: NixOS VM with OrbStack on MacOS.
- `quasar`: NixOS VM with Nvidia GPU on Unraid.
- `vortex`: VM running Minecraft Server and Pl3xMap.
- `zenith`: Oracle Cloud VM running NixOS for development and as a remote builder.

## SOPS recipients

`.sops.yaml` grants the YubiKey (`yubikey`) and Astra's Secure Enclave (`touch_id`) independent access to every file. Active secrets also list the machines that consume them through NixOS, Darwin or Home Manager. Keep values with different consumers in separate files, as with the per-host password hashes under `secrets/users/`.

When enabling or moving a service, update its recipient rule and run `sops updatekeys --yes secrets/FILE` with an existing authorized identity. Verify decryption on the destination before switching the service. When removing a machine, also run `sops rotate --in-place secrets/FILE` with a remaining identity before committing. This changes the SOPS data key. Credentials exposed in earlier Git revisions need rotation at the service to revoke their use.

## Rolling out SSH and SNMP changes

1. Before switching Quasar, Zenith or Vortex, keep an admin session open. From a second terminal, run `ssh -o BatchMode=yes -o PreferredAuthentications=publickey -o ControlPath=none yash@HOST 'sudo -n true'` against that machine's ordinary OpenSSH address. A successful exit verifies both the key and passwordless sudo. Deploy-rs logs in as `yash` and activates as root. Connections handled by Tailscale SSH use the tailnet SSH policy. Orion uses the OrbStack console.
2. Before switching Quasar, open `secrets/snmp-auth.yaml` with SOPS using the YubiKey, Touch ID on Astra, or Quasar's host identity. Add the value of `auths.homelab_v2.community` on the MikroTik as a read-only community, restricted to Quasar's polling address. Keep the old community active during the switch.
3. After switching Quasar, check that Prometheus reports `up{job="mikrotik"} == 1` on a fresh scrape. Then revoke the old community on the router and verify the next scrape succeeds.
