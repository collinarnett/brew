{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
  host = "home-assistant.${cfg.domain}";
  hass = config.services.home-assistant;
  # Files the automation, script and scene editors write to.
  editorFiles = [
    "automations.yaml"
    "scripts.yaml"
    "scenes.yaml"
  ];
  onboardingStore = "${hass.configDir}/.storage/onboarding";
  onboardingDone = pkgs.writeText "home-assistant-onboarding.json" (
    builtins.toJSON {
      version = 4;
      minor_version = 1;
      key = "onboarding";
      data.done = [
        "user"
        "core_config"
        "analytics"
        "integration"
      ];
    }
  );
in
{
  config = mkIf (cfg.enable && cfg.home-assistant.enable) {
    assertions = [
      {
        assertion = cfg.kanidm.enable;
        message = "brew.homelab.home-assistant signs in through the homelab's kanidm.";
      }
    ];

    services.home-assistant = {
      enable = true;
      extraComponents = [
        "default_config"
        # Fast zlib for the HTTP server, which warns and falls back to
        # the slow one without it.
        "isal"
      ]
      ++ lib.optional cfg.zigbee.enable "mqtt";
      customComponents = with pkgs.home-assistant-custom-components; [ auth_oidc ];
      themes = [ pkgs.home-assistant-dracula-theme ];

      config = {
        default_config = { };
        homeassistant = {
          external_url = "https://${host}";
          internal_url = "https://${host}";
          # What the onboarding wizard would have asked. The location
          # stays out of this file; Settings > System > General holds it.
          name = "Home";
          unit_system = "us_customary";
          country = "US";
          currency = "USD";
          # An empty list drops the built-in password provider, leaving
          # the one auth_oidc registers as the only way in. If kanidm is
          # unreachable, so is this UI.
          auth_providers = [ ];
        };

        # Sign-in against kanidm as a public client with PKCE.
        auth_oidc = {
          client_id = "home-assistant";
          discovery_url = "https://idm.${cfg.domain}/oauth2/openid/home-assistant/.well-known/openid-configuration";
          display_name = "Kanidm";
          # Kanidm signs ID tokens with ES256 unless legacy crypto is enabled.
          id_token_signing_alg = "ES256";
          # Kanidm names groups by SPN in the groups claim. The role is
          # only read when a user signs in for the first time.
          roles.admin = "${cfg.apps.home-assistant.adminGroup}@idm.${cfg.domain}";
          features = {
            # nginx forwards no scheme (see the vhost below), so the
            # callback URL has to be told it is https.
            force_https = true;
            # The login page goes straight to kanidm.
            default_redirect = true;
          };
        };

        # A labelled block per editor file leaves the plain automation,
        # script and scene keys free for entries written in Nix.
        "automation ui" = "!include automations.yaml";
        "script ui" = "!include scripts.yaml";
        "scene ui" = "!include scenes.yaml";

        shell_command.systemd_ready = "${config.systemd.package}/bin/systemd-notify --ready";

        automation = [
          # Home Assistant has no systemd readiness of its own. Its start
          # trigger fires once every integration is set up, and units
          # ordered after home-assistant.service wait for it. initial_state
          # overrides a toggle left off in the UI, which would otherwise
          # hold the unit in activating for good.
          {
            alias = "Report readiness to systemd";
            initial_state = true;
            triggers = [
              {
                trigger = "homeassistant";
                event = "start";
              }
            ];
            actions = [ { action = "shell_command.systemd_ready"; } ];
          }
          # Home Assistant keeps its default theme in storage and only
          # changes it through this action, so it is applied on each start.
          {
            alias = "Default theme";
            triggers = [
              {
                trigger = "homeassistant";
                event = "start";
              }
            ];
            actions = [
              {
                action = "frontend.set_theme";
                data = {
                  name = "Dracula";
                  name_dark = "Dracula";
                };
              }
            ];
          }
        ];
      };
    };

    # The readiness automation runs systemd-notify as a child of hass.
    # The recorder stage of startup has no timeout, since cutting it off
    # can interrupt a database migration, so the start job has none either.
    systemd.services.home-assistant.serviceConfig = {
      Type = "notify";
      NotifyAccess = "all";
      TimeoutStartSec = "infinity";
    };

    systemd.services.home-assistant.preStart =
      # An include that does not exist drops Home Assistant into recovery
      # mode.
      lib.concatMapStrings (file: ''
        touch ${lib.escapeShellArg "${hass.configDir}/${file}"}
      '') editorFiles
      # Until onboarding is done Home Assistant refuses every login, and
      # its wizard can only create the first account with a password.
      # With every step recorded as done it serves the login page on a
      # fresh install, and the first person through kanidm becomes the
      # owner. Home Assistant owns the file once it exists.
      + ''
        if [ ! -e ${lib.escapeShellArg onboardingStore} ]; then
          install -D -m 0600 ${onboardingDone} ${lib.escapeShellArg onboardingStore}
        fi
      '';

    services.nginx.virtualHosts.${host} = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:8123";
        proxyWebsockets = true;
        # Home Assistant answers 400 to any request carrying
        # X-Forwarded-For unless the sender is on its trusted proxy
        # list, and that list lives in its UI-managed storage where
        # configuration.yaml cannot set it. Without the header it serves
        # the request as a direct one, so nginx sends only Host and
        # Home Assistant sees every client as 127.0.0.1.
        recommendedProxySettings = false;
        extraConfig = ''
          proxy_set_header Host $host;
        '';
      };
    };
  };
}
