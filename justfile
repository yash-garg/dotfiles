default:
    @just --list --unsorted

deploy:
    #!/usr/bin/env bash
    if [[ $(uname) == "Darwin" ]]; then
        sudo darwin-rebuild switch --flake .
    else
        sudo nixos-rebuild switch --flake .
    fi

debug:
    nixos-rebuild switch --flake . --use-remote-sudo --show-trace --verbose

update:
    nix flake update

history:
    nix profile history --profile /nix/var/nix/profiles/system

gc:
    sudo nix-collect-garbage --delete-old

eval conf:
    nix eval .#{{ conf }} --apply builtins.attrNames --json

template name path:
    nix flake new --template .#templates.{{ name }} {{ path }}

check flake:
    #!/usr/bin/env bash
    if [[ $(uname) == "Darwin" ]]; then
        nom build .#darwinConfigurations.{{ flake }}.system
    else
        nom build .#nixosConfigurations.{{ flake }}.config.system.build.toplevel
    fi

update-keys:
    fd --hidden . secrets -t f -x sops updatekeys -y {}

# Run on Zenith before switching away from the original Gatus environment file.
import-gatus-pushover:
    #!/usr/bin/env bash
    set -euo pipefail
    dest=secrets/pushover.env
    [[ ! -e "$dest" ]] || { echo "$dest already exists" >&2; exit 1; }
    tmp=$(mktemp "${dest}.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    sudo awk '
        /^PUSHOVER_API_TOKEN=.+$/ { token++; print }
        /^PUSHOVER_USER_KEY=.+$/  { user++; print }
        END { if (token != 1 || user != 1) exit 1 }
    ' /run/secrets/gatus-env | sops encrypt --filename-override "$dest" > "$tmp"
    ln "$tmp" "$dest"
