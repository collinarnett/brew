{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkIf
    mkMerge
    mkOption
    types
    ;
  cfg = config.brew.homelab;
  vars = config.clan.core.vars.generators;

  # Claim kanidm adds for members of an application's user group, and
  # which oauth2-proxy requires at sign-in and at each session refresh.
  accessClaim = "homelab_access";

  # Each instance listens on its own loopback port, counted up from here
  # in name order.
  firstPort = 4190;
  instances = lib.listToAttrs (
    lib.imap0 (
      index: name:
      lib.nameValuePair name (
        cfg.forwardAuth.${name}
        // {
          address = "127.0.0.1:${toString (firstPort + index)}";
          secrets = vars."forward-auth-${name}".files;
        }
      )
    ) (lib.attrNames cfg.forwardAuth)
  );
in
{
  options.brew.homelab.forwardAuth = mkOption {
    internal = true;
    default = { };
    description = ''
      Applications with no single sign-on of their own. Each gets a
      kanidm OAuth2 client and an oauth2-proxy instance that nginx
      consults before serving its virtual host.
    '';
    type = types.attrsOf (
      types.submodule {
        options = {
          host = mkOption {
            type = types.str;
            description = "Virtual host to put behind sign-in.";
          };
          displayName = mkOption {
            type = types.str;
            description = "Name on the application's tile in kanidm.";
          };
        };
      }
    );
  };

  config = mkIf cfg.enable (mkMerge [
    {
      assertions = [
        {
          assertion = cfg.forwardAuth == { } || cfg.kanidm.enable;
          message = "brew.homelab: ${lib.concatStringsSep ", " (lib.attrNames cfg.forwardAuth)} have no sign-in of their own and need the homelab's kanidm.";
        }
      ];
    }
    (mkIf cfg.kanidm.enable {
      brew.homelab.apps = lib.mapAttrs (_: _: { }) cfg.forwardAuth;

      clan.core.vars.generators = lib.mapAttrs' (
        name: _:
        lib.nameValuePair "forward-auth-${name}" {
          # The kanidm provisioner reads the client secret to register it.
          files.client_secret.owner = "kanidm";
          files.cookie_secret = { };
          runtimeInputs = [ pkgs.coreutils ];
          script = ''
            head -c 48 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/client_secret
            head -c 32 /dev/urandom | base64 --wrap=0 | tr -- '+/' '-_' > "$out"/cookie_secret
          '';
        }
      ) cfg.forwardAuth;

      # A client per application lets kanidm refuse a person at sign-in
      # and list on its Apps page only what that person may open.
      services.kanidm.provision.systems.oauth2 = lib.mapAttrs (name: instance: {
        inherit (instance) displayName;
        originUrl = "https://${instance.host}/oauth2/callback";
        originLanding = "https://${instance.host}";
        basicSecretFile = instance.secrets.client_secret.path;
        preferShortUsername = true;
        scopeMaps.${cfg.apps.${name}.userGroup} = [
          "openid"
          "profile"
          "email"
        ];
        claimMaps.${accessClaim}.valuesByGroup.${cfg.apps.${name}.userGroup} = [ name ];
      }) instances;

      systemd.services = lib.mapAttrs' (
        name: instance:
        lib.nameValuePair "oauth2-proxy-${name}" {
          description = "Sign-in for ${instance.displayName}";
          wantedBy = [ "multi-user.target" ];
          after = [
            "network-online.target"
            "kanidm.service"
          ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            DynamicUser = true;
            LoadCredential = [
              "client_secret:${instance.secrets.client_secret.path}"
              "cookie_secret:${instance.secrets.cookie_secret.path}"
            ];
            Restart = "on-failure";
            ExecStart = lib.escapeShellArgs [
              (lib.getExe pkgs.oauth2-proxy)
              "--http-address=${instance.address}"
              "--reverse-proxy=true"
              "--trusted-proxy-ip=127.0.0.1/32"
              "--provider=oidc"
              "--oidc-issuer-url=https://idm.${cfg.domain}/oauth2/openid/${name}"
              "--client-id=${name}"
              "--client-secret-file=%d/client_secret"
              "--cookie-secret-file=%d/cookie_secret"
              # A browser sends a cookie set for the parent domain to every
              # host under it. A name unique to this application keeps the
              # proxy from reading a session it cannot verify.
              "--cookie-name=_oauth2_proxy_${name}"
              "--redirect-url=https://${instance.host}/oauth2/callback"
              "--code-challenge-method=S256"
              "--skip-provider-button=true"
              "--email-domain=*"
              # Naming an allowed group would otherwise add kanidm's own
              # groups scope, which this client is not granted.
              "--scope=openid profile email"
              "--set-xauthrequest=true"
              # The session user (X-User to backends) is the short username.
              "--user-id-claim=preferred_username"
              # Kanidm access tokens live 15 minutes; refreshing the
              # session just before expiry avoids a visible re-auth
              # redirect. Kanidm reissues the claim on each refresh, so a
              # person removed from the group is signed out by the next.
              "--cookie-refresh=14m"
              "--oidc-groups-claim=${accessClaim}"
              "--allowed-group=${name}"
            ];
          };
        }
      ) instances;

      services.nginx.virtualHosts = lib.mapAttrs' (
        _: instance:
        lib.nameValuePair instance.host {
          extraConfig = ''
            auth_request /oauth2/auth;
            error_page 401 = /oauth2/sign_in;
          '';
          locations = {
            "/".extraConfig = ''
              auth_request_set $user $upstream_http_x_auth_request_user;
              auth_request_set $email $upstream_http_x_auth_request_email;
              auth_request_set $auth_cookie $upstream_http_set_cookie;
              proxy_set_header X-User $user;
              proxy_set_header X-Email $email;
              # Carries the refreshed session cookie back to the browser.
              add_header Set-Cookie $auth_cookie;
            '';
            "/oauth2/" = {
              proxyPass = "http://${instance.address}";
              extraConfig = ''
                auth_request off;
                proxy_set_header X-Scheme $scheme;
                # Where sign-in returns the browser to.
                proxy_set_header X-Auth-Request-Redirect $request_uri;
              '';
            };
            "= /oauth2/auth" = {
              proxyPass = "http://${instance.address}";
              extraConfig = ''
                auth_request off;
                proxy_set_header X-Scheme $scheme;
                # An auth subrequest carries the headers without the body.
                proxy_set_header Content-Length "";
                proxy_pass_request_body off;
              '';
            };
          };
        }
      ) instances;
    })
  ]);
}
