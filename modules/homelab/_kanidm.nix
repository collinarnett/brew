{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
  vars = config.clan.core.vars.generators;
  acmeDir = config.security.acme.certs."idm.${cfg.domain}".directory;
  provision = config.services.kanidm.provision;
  userAndAdmin.roles = [
    "user"
    "admin"
  ];

  # Prints the link where a person sets up their sign-in. Kanidm stores no
  # credential for a person it has only been told about.
  invite = pkgs.writeShellApplication {
    name = "homelab-invite";
    runtimeInputs = [
      config.services.kanidm.package
      pkgs.coreutils
    ];
    text = ''
      people=(${lib.escapeShellArgs (lib.attrNames cfg.users)})
      usage() {
        echo "usage: homelab-invite <username> [valid-for-seconds]" >&2
        echo "people: ''${people[*]}" >&2
        exit 2
      }
      [ $# -ge 1 ] && [ $# -le 2 ] || usage
      person=$1
      # Kanidm accepts 300 to 86400 seconds.
      ttl=''${2:-86400}
      known=false
      for name in "''${people[@]}"; do
        [ "$name" = "$person" ] && known=true
      done
      if ! $known; then
        echo "homelab-invite: $person is not in brew.homelab.users" >&2
        usage
      fi
      password_file=${lib.escapeShellArg provision.idmAdminPasswordFile}
      if [ ! -r "$password_file" ]; then
        echo "homelab-invite: cannot read $password_file; run it as root" >&2
        exit 1
      fi
      # The CLI keeps its login token under ~/.cache.
      HOME=$(mktemp -d)
      export HOME
      trap 'rm -rf "$HOME"' EXIT
      export KANIDM_URL=${lib.escapeShellArg provision.instanceUrl}
      export KANIDM_NAME=idm_admin
      KANIDM_PASSWORD=$(< "$password_file") kanidm login
      kanidm person credential create-reset-token --ttl "$ttl" "$person"
    '';
  };
in
{
  config = mkIf (cfg.enable && cfg.kanidm.enable) {
    brew.homelab.apps = {
      kavita = mkIf cfg.kavita.enable userAndAdmin;
      jellyfin = mkIf cfg.jellyfin.enable userAndAdmin;
      sparkyfitness = mkIf cfg.sparkyfitness.enable userAndAdmin;
      openproject = mkIf cfg.openproject.enable userAndAdmin;
      home-assistant = mkIf cfg.home-assistant.enable userAndAdmin;
    };

    environment.systemPackages = [ invite ];

    clan.core.vars.generators.kanidm_admin_password = {
      files.kanidm_admin_password.owner = "kanidm";
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 32 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/kanidm_admin_password
      '';
    };

    clan.core.vars.generators.kanidm_idm_admin_password = {
      files.kanidm_idm_admin_password.owner = "kanidm";
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 32 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/kanidm_idm_admin_password
      '';
    };

    # Provisioning runs inside kanidm.service as the kanidm user, so it
    # needs direct read access to the client secret shared with Kavita.
    clan.core.vars.generators.kavita_oidc_client_secret.files.kavita_oidc_client_secret.owner =
      mkIf cfg.kavita.enable "kanidm";

    clan.core.vars.generators.jellyfin_oidc_client_secret = mkIf cfg.jellyfin.enable {
      files.jellyfin_oidc_client_secret.owner = "kanidm";
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 48 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/jellyfin_oidc_client_secret
      '';
    };

    # Kanidm terminates its own TLS even behind the reverse proxy, so it
    # gets a real certificate through the route53 DNS challenge, as the
    # same acme Roles Anywhere identity as the other certs.
    security.acme = {
      acceptTerms = true;
      certs."idm.${cfg.domain}" = {
        email = "collin@arnett.it";
        dnsProvider = "route53";
        group = "kanidm";
        environmentFile = pkgs.writeText "kanidm-acme-env" ''
          AWS_SHARED_CREDENTIALS_FILE=${config.brew.infra.awsIdentities.acme.credentialsFile}
          AWS_PROFILE=default
          AWS_REGION=us-east-1
        '';
        reloadServices = [ "kanidm.service" ];
      };
    };
    users.users.nginx.extraGroups = [ "kanidm" ];

    services.kanidm = {
      package = pkgs.kanidmWithSecretProvisioning_1_12;
      server.enable = true;
      server.settings = {
        origin = "https://idm.${cfg.domain}";
        domain = "idm.${cfg.domain}";
        # The pcie-passthrough VM forwards 8443 and 8444 on the host.
        bindaddress = "127.0.0.1:8445";
        tls_chain = "${acmeDir}/fullchain.pem";
        tls_key = "${acmeDir}/key.pem";
        # Trust X-Forwarded-For from nginx so rate limiting and audit
        # logs see real client addresses instead of 127.0.0.1.
        http_client_address_info.x-forward-for = [ "127.0.0.1" ];
      };

      provision = {
        enable = true;
        adminPasswordFile = vars.kanidm_admin_password.files.kanidm_admin_password.path;
        idmAdminPasswordFile = vars.kanidm_idm_admin_password.files.kanidm_idm_admin_password.path;

        # A group per application and role. Each client below grants its
        # scopes to its own user group, so kanidm refuses anyone outside
        # it and shows a person only their applications.
        groups = lib.genAttrs (lib.concatMap (app: lib.concatMap app.groupsFor app.roles) (
          lib.attrValues cfg.apps
        )) (_: { });

        persons = lib.mapAttrs (_: user: {
          inherit (user) displayName;
          mailAddresses = [ user.mailAddress ];
          groups = lib.concatLists (
            lib.mapAttrsToList (
              app: role: lib.optionals (role != null) (cfg.apps.${app}.groupsFor role)
            ) user.access
          );
        }) cfg.users;

        systems.oauth2.kavita = mkIf cfg.kavita.enable {
          displayName = "Kavita";
          originUrl = "https://books.${cfg.domain}/signin-oidc";
          originLanding = "https://books.${cfg.domain}";
          basicSecretFile = vars.kavita_oidc_client_secret.files.kavita_oidc_client_secret.path;
          preferShortUsername = true;
          scopeMaps.${cfg.apps.kavita.userGroup} = [
            "openid"
            "profile"
            "email"
            "offline_access"
          ];
          # Kavita reads roles from the "groups" claim with prefix "kavita-",
          # at each sign-in. It turns away a person holding neither Login
          # nor Admin, and shows one without Admin only the libraries
          # named here.
          claimMaps.groups = {
            joinType = "array";
            valuesByGroup = {
              ${cfg.apps.kavita.userGroup} = [
                "kavita-Login"
              ]
              ++ map (library: "kavita-library-${library}") cfg.kavita.libraries;
              ${cfg.apps.kavita.adminGroup} = [ "kavita-Admin" ];
            };
          };
        };

        systems.oauth2.jellyfin = mkIf cfg.jellyfin.enable {
          displayName = "Jellyfin";
          originUrl = "https://media.${cfg.domain}/sso/OID/redirect/kanidm";
          originLanding = "https://media.${cfg.domain}";
          basicSecretFile = vars.jellyfin_oidc_client_secret.files.jellyfin_oidc_client_secret.path;
          preferShortUsername = true;
          # jellyfin-plugin-sso cannot validate ES256 tokens; legacy RS256
          # crypto is required.
          enableLegacyCrypto = true;
          scopeMaps.${cfg.apps.jellyfin.userGroup} = [
            "openid"
            "profile"
            "email"
          ];
          # The claim values must match the AdminRoles and Roles strings
          # in the SSO plugin's configuration (SSO-Auth.xml).
          claimMaps.groups = {
            joinType = "array";
            valuesByGroup = {
              ${cfg.apps.jellyfin.adminGroup} = [ "jellyfin-admins" ];
              ${cfg.apps.jellyfin.userGroup} = [ "jellyfin-users" ];
            };
          };
        };

        systems.oauth2.sparkyfitness = mkIf cfg.sparkyfitness.enable {
          displayName = "SparkyFitness";
          originUrl = "https://fitness.${cfg.domain}/api/auth/sso/callback/kanidm";
          originLanding = "https://fitness.${cfg.domain}";
          basicSecretFile = vars.sparkyfitness.files.oidc_client_secret.path;
          preferShortUsername = true;
          scopeMaps.${cfg.apps.sparkyfitness.userGroup} = [
            "openid"
            "profile"
            "email"
          ];
          # SPARKY_FITNESS_OIDC_ADMIN_GROUP names this value; members get the
          # SparkyFitness admin role at each sign-in and lose it otherwise.
          claimMaps.groups = {
            joinType = "array";
            valuesByGroup.${cfg.apps.sparkyfitness.adminGroup} = [ "sparkyfitness-admins" ];
          };
        };

        systems.oauth2.openproject = mkIf cfg.openproject.enable {
          displayName = "OpenProject";
          originUrl = "https://projects.${cfg.domain}/auth/kanidm/callback";
          originLanding = "https://projects.${cfg.domain}";
          basicSecretFile = vars.openproject.files.oidc_client_secret.path;
          preferShortUsername = true;
          # OpenProject's OIDC client sends no PKCE challenge.
          allowInsecureClientDisablePkce = true;
          scopeMaps.${cfg.apps.openproject.userGroup} = [
            "openid"
            "profile"
            "email"
          ];
          # OPENPROJECT_OPENID__CONNECT_KANIDM_ATTRIBUTE__MAP_ADMIN names this
          # claim; OpenProject reads its value as a boolean.
          claimMaps.openproject_admin = {
            joinType = "ssv";
            valuesByGroup.${cfg.apps.openproject.adminGroup} = [ "true" ];
          };
        };

        systems.oauth2.home-assistant = mkIf cfg.home-assistant.enable {
          displayName = "Home Assistant";
          originUrl = "https://home-assistant.${cfg.domain}/auth/oidc/callback";
          originLanding = "https://home-assistant.${cfg.domain}/auth/oidc/welcome";
          # auth_oidc holds no client secret; kanidm enforces PKCE on
          # public clients.
          public = true;
          preferShortUsername = true;
          # The groups scope carries the SPN auth_oidc's admin role
          # matches against.
          scopeMaps.${cfg.apps.home-assistant.userGroup} = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
        };
      };
    };

    # The certificate must exist before kanidm can start.
    systemd.services.kanidm = {
      after = [ "acme-finished-idm.${cfg.domain}.target" ];
      wants = [ "acme-finished-idm.${cfg.domain}.target" ];
    };

    # Kanidm refuses plaintext HTTP, so nginx re-encrypts to the backend;
    # the SNI needs pinning since the dial address is 127.0.0.1 but the
    # backend cert is for the idm subdomain.
    services.nginx.virtualHosts."idm.${cfg.domain}" = {
      # Serve the same DNS-challenge certificate kanidm terminates with;
      # nginx joins the kanidm group to read it.
      useACMEHost = "idm.${cfg.domain}";
      forceSSL = true;
      locations."/" = {
        proxyPass = "https://${config.services.kanidm.server.settings.bindaddress}";
        extraConfig = ''
          proxy_ssl_server_name on;
          proxy_ssl_name idm.${cfg.domain};
        '';
      };
    };
  };
}
