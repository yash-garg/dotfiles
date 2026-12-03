{
  lib,
  config,
  pkgs,
  namespace,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.opencode;

  sp = pkgs.fetchFromGitHub {
    owner = "obra";
    repo = "superpowers";
    rev = "22f0b463e7a5e579904dd6211a520321035526f7";
    hash = "sha256-rP5YsyGuPd9YSW/Fj3aukrq1bLuV+nwwQMK4JaZQgkI=";
  };

  flutter = pkgs.fetchFromGitHub {
    owner = "flutter";
    repo = "agent-plugins";
    rev = "ff6d472ee66dbed566c4500edee460c94fde0a02";
    hash = "sha256-iS9CDODAxApElsxc7QDUyhIpvhm5ye8HfMa74lGloaM=";
  };

  mp = pkgs.fetchFromGitHub {
    owner = "mattpocock";
    repo = "skills";
    rev = "bbadaa631c37af594e5a05c9cefacd9956136b18";
    hash = "sha256-Y+tDX8bKHQ5hGp0R+DSmF2qs8r2tdBg/f4SA9kSeAm4=";
  };

  allSkills = pkgs.runCommand "opencode-skills" { } ''
    mkdir "$out"
    for d in \
      ${sp}/skills/* \
      ${flutter}/skills/* \
      ${mp}/skills/engineering/* \
      ${mp}/skills/productivity/* \
      ${mp}/skills/misc/*; do
      [ -d "$d" ] && ln -s "$d" "$out/$(basename "$d")"
    done
  '';

  permissions = builtins.toJSON (builtins.fromJSON (builtins.readFile ./permissions.json));
in
{
  options.${namespace}.opencode = {
    enable = mkEnableOption "opencode AI coding assistant";
  };

  config = mkIf cfg.enable {
    sops.secrets.opencode-api-key = {
      sopsFile = lib.dots.get-file "secrets/opencode.yaml";
      key = "api_key";
    };

    sops.secrets.opencode-base-url = {
      sopsFile = lib.dots.get-file "secrets/opencode.yaml";
      key = "base_url";
    };

    sops.templates."opencode.jsonc" = {
      path = "${config.home.homeDirectory}/.config/opencode/opencode.jsonc";
      content =
        let
          key = config.sops.placeholder."opencode-api-key";
          base = config.sops.placeholder."opencode-base-url";
        in
        ''
          {
            "$schema": "https://opencode.ai/config.json",
            "plugins": ["superpowers@git+https://github.com/obra/superpowers.git"],
            "permissions": ${permissions},
            "providers": {
              "anthropic":  { "settings": { "apiKey": "${key}", "baseURL": "${base}/anthropic"  } },
              "openai":     { "settings": { "apiKey": "${key}", "baseURL": "${base}/openai"     } },
              "google":     { "settings": { "apiKey": "${key}", "baseURL": "${base}/google"     } },
              "deepseek":   { "settings": { "apiKey": "${key}", "baseURL": "${base}/deepseek"   } },
              "xai":        { "settings": { "apiKey": "${key}", "baseURL": "${base}/xai"        } },
              "moonshotai": { "settings": { "apiKey": "${key}", "baseURL": "${base}/kimi"       } },
              "alibaba":    { "settings": { "apiKey": "${key}", "baseURL": "${base}/alibaba"    } }
            },
            "mcp": {
              "servers": {
                "context7": { "type": "remote", "url": "https://mcp.context7.com/mcp" },
                "tripsy":   { "type": "remote", "url": "https://mcp.tripsy.app" }
              }
            }
          }
        '';
    };

    programs.opencode = enabled // {
      skills = "${allSkills}";
      cli = {
        theme = {
          name = "system";
        };
        animations = true;
        diffs = {
          wrap = "word";
        };
        session = {
          sidebar = "hide";
          scrollbar = true;
          thinking = "show";
        };
        tabs = {
          layout = "horizontal";
          mode = "off";
        };
      };
    };
  };
}
