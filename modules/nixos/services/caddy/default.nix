{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.dots.services.caddy;

  cloudflareIPs = [
    "173.245.48.0/20"
    "103.21.244.0/22"
    "103.22.200.0/22"
    "103.31.4.0/22"
    "141.101.64.0/18"
    "108.162.192.0/18"
    "190.93.240.0/20"
    "188.114.96.0/20"
    "197.234.240.0/22"
    "198.41.128.0/17"
    "162.158.0.0/15"
    "104.16.0.0/13"
    "104.24.0.0/14"
    "172.64.0.0/13"
    "131.0.72.0/22"
    "2400:cb00::/32"
    "2606:4700::/32"
    "2803:f800::/32"
    "2405:b500::/32"
    "2405:8100::/32"
    "2a06:98c0::/29"
    "2c0f:f248::/32"
  ];

  # Publish the address Caddy derived for this connection on every proxy hop.
  clientHeaders = ''
    header_up X-Forwarded-For {client_ip}
    header_up X-Real-IP {client_ip}
    header_up X-Forwarded-Host {host}
    header_up -Forwarded
    header_up -CF-Connecting-IP
    header_up -True-Client-IP
  '';

  # Common utilities
  normalizeUpstream = u: if hasPrefix "http://" u || hasPrefix "https://" u then u else "http://${u}";

  originTLS = optionalString cfg.requireHybridTLS ''
    tls {
      protocols tls1.3
      curves x25519mlkem768
    }
  '';

  # Failover options for multiple upstreams
  failoverOpts = ''
    lb_policy first
    lb_retries 2
    health_interval 10s
    health_timeout 3s
    fail_duration 5s
    # Skip a failed primary on the first retry, even for an isolated request.
    max_fails 1
    lb_try_duration 10s
    lb_try_interval 10ms
  '';

  # Timeout options generator
  mkTimeoutOpts =
    {
      tlsServerName ? null,
      isWebSocket ? false,
      readTimeout ? "10s",
    }:
    ''
      transport http {
        ${optionalString (tlsServerName != null) ''
          tls
          tls_server_name ${tlsServerName}
          tls_curves x25519mlkem768
          versions ${if isWebSocket then "1.1" else "2"}
        ''}
        read_timeout ${if isWebSocket then "0" else readTimeout}
        write_timeout ${if isWebSocket then "0" else "10s"}
        dial_timeout 3s
        keepalive 30s
        keepalive_idle_conns 10
      }
    '';

  # Forward auth snippet
  forwardAuthSnippet =
    let
      authHost = if cfg.auth.url != "" then cfg.auth.url else "localhost:${toString cfg.auth.port}";
    in
    ''
      forward_auth ${authHost} {
        uri /api/authz/forward-auth
        copy_headers Remote-User Remote-Groups Remote-Email Remote-Name
        ${clientHeaders}
        header_up X-Forwarded-Proto https
      }
    '';

  # WebSocket-aware reverse proxy
  mkReverseProxy =
    {
      upstreams,
      headers,
      hasMultiple ? false,
    }:
    ''
      @ws {
        header Connection *Upgrade*
        header Upgrade websocket
      }
      reverse_proxy @ws ${upstreams} {
        ${headers}
      }
      reverse_proxy ${upstreams} {
        ${headers}
        ${optionalString hasMultiple failoverOpts}
      }
    '';

  # Generic service handler - used for all service routing
  # mode: "handle" (inside wildcard block), "site" (standalone), "internal" (HTTP listener)
  mkServiceBlock =
    {
      name,
      svc,
      mode ? "handle",
    }:
    let
      subdomain = if svc.subdomain != null then svc.subdomain else name;
      host = "${subdomain}.${svc.domain}";
      upstream = normalizeUpstream svc.upstream;
      hasMultiple = svc.fallback != null;
      upstreams = if hasMultiple then "${upstream} ${normalizeUpstream svc.fallback}" else upstream;

      # Forward auth and inter-Caddy hops still need the session. Only filter
      # the final request to an application, including WebSocket handshakes.
      headers = ''
        header_up Host {host}
        ${clientHeaders}
        header_up X-Forwarded-Proto ${if mode == "internal" then "https" else "{scheme}"}
      ''
      + optionalString (!svc.passAutheliaSession) ''
        header_up Cookie "((^|;)[[:blank:]]*authelia_session[[:blank:]]*=)[^;]*" "$1"
      '';

      handleContent = ''
        route {
          # Only Authelia may provide identity. WSGI also normalizes underscores.
          request_header -Remote-User
          request_header -Remote-Email
          request_header -Remote-Groups
          request_header -Remote-Name
          request_header -Remote_User
          request_header -Remote_Email
          request_header -Remote_Groups
          request_header -Remote_Name
          ${optionalString (svc.redirectRoot != null) ''
            @root path /
            redir @root ${svc.redirectRoot} permanent
          ''}
          ${optionalString (cfg.auth.enable && svc.auth) forwardAuthSnippet}
          ${svc.extraConfig}
          ${mkReverseProxy { inherit upstreams headers hasMultiple; }}
        }
      '';
    in
    if mode == "site" then
      ''
        ${host} {
          ${originTLS}
          ${accessLog}
          ${handleContent}
        }
      ''
    else
      ''
        @svc_${name} host ${host}
        handle @svc_${name} {
          ${handleContent}
        }
      '';

  # Server proxy for ingress (Zenith -> backend Caddy)
  mkServerProxy =
    host: srv:
    let
      matcher = "server_${replaceStrings [ "." ] [ "_" ] host}";
      hasMultiple = srv.fallback != null;
      upstreams = if hasMultiple then "${srv.address} ${srv.fallback}" else srv.address;
      tlsServerName = if hasPrefix "https://" srv.address then host else null;

      headers = ''
        header_up Host {host}
        ${clientHeaders}
        header_up X-Forwarded-Proto {scheme}
        ${optionalString hasMultiple failoverOpts}
      '';
    in
    ''
      @${matcher} host ${host}
      handle @${matcher} {
        @ws {
          header Connection *Upgrade*
          header Upgrade websocket
        }
        reverse_proxy @ws ${upstreams} {
          ${headers}
          ${mkTimeoutOpts {
            inherit tlsServerName;
            isWebSocket = true;
          }}
        }
        reverse_proxy ${upstreams} {
          ${headers}
          ${mkTimeoutOpts {
            inherit tlsServerName;
            inherit (srv) readTimeout;
          }}
        }
      }
    '';

  # Domain handling
  allHosts = flatten (mapAttrsToList (_: srv: srv.hosts) cfg.servers);
  getDomain = host: concatStringsSep "." (tail (splitString "." host));
  serverDomains = unique (map getDomain allHosts);
  serviceDomains = unique (map (svc: svc.domain) (attrValues cfg.services));
  ingressDomains = unique (serverDomains ++ serviceDomains);

  servicesForDomain =
    domain:
    mapAttrsToList (name: svc: { inherit name svc; }) (
      filterAttrs (_: svc: svc.domain == domain) cfg.services
    );

  # Access logs go to the journal without request URIs, credentials or response headers.
  accessLog = ''
    log {
      output stderr
      format filter {
        wrap json
        fields {
          request>uri delete
          request>headers delete
          resp_headers delete
          user_id delete
        }
      }
    }
  '';

  # Wildcard domain block with all services
  mkDomainBlock =
    domain:
    let
      services = servicesForDomain domain;
      serviceHandles = map (
        { name, svc }:
        mkServiceBlock {
          inherit name svc;
          mode = "handle";
        }
      ) services;
    in
    ''
      *.${domain} {
        ${originTLS}
        ${accessLog}
        ${concatMapStrings (
          srv:
          concatMapStrings (host: mkServerProxy host srv) (filter (host: getDomain host == domain) srv.hosts)
        ) (attrValues cfg.servers)}
        ${concatStrings serviceHandles}
        handle {
          redir https://youtu.be/dQw4w9WgXcQ 301
        }
      }
    '';

  # Config blocks
  ingressConfig = optionalString (ingressDomains != [ ]) (
    concatStrings (map mkDomainBlock ingressDomains)
  );

  standaloneConfig = optionalString (cfg.services != { }) (
    concatStrings (
      mapAttrsToList (
        name: svc:
        mkServiceBlock {
          inherit name svc;
          mode = "site";
        }
      ) (filterAttrs (_: svc: !(elem svc.domain ingressDomains)) cfg.services)
    )
  );

  internalListenerConfig = optionalString (cfg.internal.enable && cfg.services != { }) ''
    :${toString cfg.internal.port} {
      ${accessLog}
      ${concatStrings (
        mapAttrsToList (
          name: svc:
          mkServiceBlock {
            inherit name svc;
            mode = "internal";
          }
        ) cfg.services
      )}
      handle {
        respond "Not found" 404
      }
    }
  '';

  # Option types
  serviceSubmodule = types.submodule (_: {
    options = {
      subdomain = mkOpt (types.nullOr types.str) null "Subdomain (defaults to attribute name)";
      domain = mkOpt types.str cfg.domain "Domain for this service";
      upstream = mkOpt types.str "" "Upstream URL";
      fallback = mkOpt (types.nullOr types.str) null "Fallback upstream (for failover)";
      auth = mkBoolOpt true "Require authentication";
      passAutheliaSession = mkBoolOpt false "Pass the Authelia session cookie value to this upstream";
      extraConfig = mkOpt types.lines "" "Additional directives for this service's Caddy route";
      redirectRoot = mkOpt (types.nullOr types.str) null "Redirect / to this path";
    };
  });

  serverSubmodule = types.submodule {
    options = {
      address = mkOpt types.str "" "Primary upstream address";
      fallback = mkOpt (types.nullOr types.str) null "Fallback upstream address";
      hosts = mkOpt (types.listOf types.str) [ ] "Hostnames to route";
      readTimeout = mkOpt types.str "10s" "Maximum wait for a read from the HTTP upstream";
    };
  };
in
{
  options.dots.services.caddy = {
    enable = mkEnableOption "Caddy reverse proxy";
    domain = mkOpt types.str "ipx.ovh" "Base domain";
    requireHybridTLS = mkEnableOption "Require TLS 1.3 hybrid key exchange for managed origin sites";
    ingressProxies =
      mkOpt (types.listOf types.str) [ ]
        "Ingress addresses trusted to supply X-Forwarded-For on HTTPS";

    auth = {
      enable = mkBoolOpt false "Enable forward auth";
      port = mkOpt types.int ports.authelia "Authelia port";
      url = mkOpt types.str "" "Remote auth URL";
    };

    internal = {
      enable = mkBoolOpt false "Enable internal HTTP listener for proxied traffic";
      port = mkOpt types.int ports.caddy "Internal HTTP port";
      trustedProxies =
        mkOpt (types.listOf types.str) [ ]
          "Verified proxy addresses allowed to supply client IPs to the internal listener";
    };

    servers = mkOpt (types.attrsOf serverSubmodule) { } "Backend servers for ingress";
    services = mkOpt (types.attrsOf serviceSubmodule) { } "Services to proxy";
  };

  config = mkIf cfg.enable {
    sops.secrets = {
      cf-env = {
        sopsFile = lib.dots.get-file "secrets/cloudflare.env";
        format = "dotenv";
        owner = config.services.caddy.user;
        inherit (config.services.caddy) group;
      };
      caddy-origin-cert = {
        sopsFile = lib.dots.get-file "secrets/cert.pem";
        format = "binary";
        owner = config.services.caddy.user;
        inherit (config.services.caddy) group;
      };
    };

    networking.firewall.interfaces.tailscale0.allowedTCPPorts =
      mkIf (cfg.internal.enable && config.services.tailscale.enable)
        [
          cfg.internal.port
        ];

    # Disable MPTCP for CVE-2026-98432
    # Caddy is directly vulnerable due to Go runtime binding MPTCP sockets
    # Restarting caddy required after changing this
    boot.kernel.sysctl = {
      "net.mptcp.enabled" = 0;
    };

    services = {
      caddy = enabled // {
        package = pkgs.caddy.withPlugins {
          plugins = [ "github.com/caddy-dns/cloudflare@v0.2.3" ];
          hash = "sha256-4Y3JgKVCpB5BD9bh3g3Q70o/hbK7uU53QUR1meu+EeA=";
        };
        environmentFile = config.sops.secrets.cf-env.path;
        globalConfig = ''
          acme_dns cloudflare {env.CF_DNS_API_TOKEN}
          key_type p384
          email spam@${cfg.domain}
          metrics
          servers :443 {
            protocols h1 h2
            ${
              if cfg.ingressProxies == [ ] then
                ''
                  trusted_proxies static ${concatStringsSep " " cloudflareIPs}
                  client_ip_headers CF-Connecting-IP
                ''
              else
                ''
                  trusted_proxies static ${concatStringsSep " " cfg.ingressProxies}
                  client_ip_headers X-Forwarded-For
                ''
            }
            trusted_proxies_strict
          }
          ${optionalString cfg.internal.enable ''
            servers :${toString cfg.internal.port} {
              trusted_proxies static 127.0.0.1/32 ::1/128 ${concatStringsSep " " cfg.internal.trustedProxies}
              client_ip_headers X-Forwarded-For
              trusted_proxies_strict
            }
          ''}
        '';
        logFormat = ''
          output file /var/log/caddy/caddy_main.log {
            roll_size 100MiB
            roll_keep 5
            roll_keep_for 100d
          }
          format json
          level INFO
        '';
        extraConfig = ingressConfig + standaloneConfig + internalListenerConfig;
      };

      prometheus.scrapeConfigs = [
        {
          job_name = "caddy";
          static_configs = [ { targets = [ "localhost:2019" ]; } ];
        }
      ];
    };
  };
}
