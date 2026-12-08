# Dotfiles

Run `just deploy` from this checkout on the host you want to update.

| Host | System |
| --- | --- |
| Astra | 14″ MacBook Pro, M4 Pro, 24 GB RAM |
| Aurora | 16″ MacBook Pro, M4 Pro, 48 GB RAM |
| Orion | NixOS VM on macOS with OrbStack |
| Quasar | NixOS VM on Unraid with an NVIDIA GPU |
| Vortex | Minecraft and Pl3xMap server |
| Zenith | Oracle Cloud NixOS VM and remote builder |

## Secrets

The YubiKey and Astra’s Secure Enclave can each decrypt every SOPS file. Machines get access to the files they consume. Keep values used by different hosts in separate files. [Recipient rules](.sops.yaml)

After changing a recipient rule, run `sops updatekeys --yes secrets/FILE` with an authorized identity and verify decryption on the destination. When removing a recipient, also run `sops rotate --in-place secrets/FILE` with a remaining identity. To revoke credentials readable in older Git revisions, rotate them at the issuing service.

## PostgreSQL

Quasar and Zenith run PostgreSQL 19. [Database access and recovery](modules/nixos/services/postgresql/README.md)
