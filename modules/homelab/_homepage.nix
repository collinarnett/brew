{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkIf
    optional
    filter
    any
    attrValues
    ;
  cfg = config.brew.homelab;
  vars = config.clan.core.vars.generators;

  # Jinja expression Home Assistant evaluates to the total over every
  # sensor of one device class. Sensors that are unavailable count as 0.
  sumOfSensors =
    deviceClass:
    "states.sensor | selectattr('attributes.device_class', 'defined') | selectattr('attributes.device_class', 'eq', '${deviceClass}') | map(attribute='state') | map('float', 0) | sum";

  mediaGroup =
    optional cfg.jellyfin.enable {
      Jellyfin = {
        href = "https://media.${cfg.domain}";
        icon = "jellyfin.png";
        description = "Movies, TV, and music";
        siteMonitor = "http://127.0.0.1:8096";
      };
    }
    ++ optional cfg.kavita.enable {
      Kavita = {
        href = "https://books.${cfg.domain}";
        icon = "kavita.png";
        description = "Ebook library and reader";
        siteMonitor = "http://${config.services.kavita.settings.IpAddresses}:${toString config.services.kavita.settings.Port}";
      };
    }
    ++ optional cfg.rqbit.enable {
      rqbit = {
        href = "https://torrents.${cfg.domain}/web/";
        icon = "mdi-download";
        description = "Torrent client";
        siteMonitor = "http://${config.services.rqbit.httpHost}:${toString config.services.rqbit.httpPort}";
      };
    };

  homeGroup =
    optional cfg.grocy.enable {
      Grocy = {
        href = "https://grocy.${cfg.domain}";
        icon = "grocy.png";
        description = "Groceries and household";
        siteMonitor = "https://grocy.${cfg.domain}";
      };
    }
    ++ optional cfg.monica.enable {
      Monica = {
        href = "https://monica.${cfg.domain}";
        icon = "monica.png";
        description = "Personal CRM";
        siteMonitor = "https://monica.${cfg.domain}";
      };
    }
    ++ optional cfg.sparkyfitness.enable {
      SparkyFitness = {
        href = "https://fitness.${cfg.domain}";
        icon = "sparky-fitness.png";
        description = "Nutrition and fitness tracker";
        siteMonitor = "http://127.0.0.1:${toString config.services.sparkyfitness.port}";
      };
    };

  automationGroup =
    optional cfg.home-assistant.enable {
      "Home Assistant" = {
        href = "https://home-assistant.${cfg.domain}";
        icon = "home-assistant.png";
        description = "Home automation";
        siteMonitor = "http://127.0.0.1:8123";
        # Both figures add up every sensor of the matching device class,
        # so a newly paired metering plug is counted without being named
        # here.
        widget = {
          type = "homeassistant";
          url = "http://127.0.0.1:8123";
          key = "{{HOMEPAGE_VAR_HOME_ASSISTANT_TOKEN}}";
          custom = [
            {
              label = "Power";
              template = "{{ ${sumOfSensors "power"} | round(0) | int }} W";
            }
            {
              label = "Energy";
              template = "{{ ${sumOfSensors "energy"} | round(1) }} kWh";
            }
          ];
        };
      };
    }
    ++ optional cfg.zigbee.enable {
      Zigbee2MQTT = {
        href = "https://zigbee.${cfg.domain}";
        icon = "zigbee2mqtt.png";
        description = "Zigbee devices and pairing";
        siteMonitor = "http://${config.services.zigbee2mqtt.settings.frontend.host}:${toString config.services.zigbee2mqtt.settings.frontend.port}";
      };
    };

  toolsGroup =
    optional cfg.searx.enable {
      SearXNG = {
        href = "https://search.${cfg.domain}";
        icon = "searxng.png";
        description = "Metasearch";
        siteMonitor = "http://${config.services.searx.settings.server.bind_address}:${toString config.services.searx.settings.server.port}";
      };
    }
    ++ optional cfg.radicle.enable {
      Radicle = {
        href = "https://garden.${cfg.domain}";
        icon = "mdi-source-branch";
        description = "Code forge";
        siteMonitor = "http://${config.services.radicle.httpd.listenAddress}:${toString config.services.radicle.httpd.listenPort}";
      };
    }
    ++ optional cfg.kanidm.enable {
      Kanidm = {
        href = "https://idm.${cfg.domain}";
        icon = "kanidm.png";
        description = "Single sign-on";
        siteMonitor = "https://idm.${cfg.domain}";
      };
    };

  systemGroup = optional config.brew.apcupsd.enable {
    UPS = {
      description = "Battery backup";
      icon = "mdi-battery-charging";
      widget = {
        type = "apcups";
        url = "tcp://127.0.0.1:3551";
      };
    };
  };

  securityGroup = optional cfg.crowdsec.enable {
    CrowdSec = {
      href = "https://app.crowdsec.net";
      icon = "crowdsec.png";
      description = "Intrusion detection";
      siteMonitor = "http://${config.services.crowdsec.settings.config.api.server.listen_uri}/health";
      widget = {
        type = "crowdsec";
        url = "http://${config.services.crowdsec.settings.config.api.server.listen_uri}";
        username = "{{HOMEPAGE_VAR_CROWDSEC_LOGIN}}";
        password = "{{HOMEPAGE_VAR_CROWDSEC_PASSWORD}}";
      };
    };
  };
in
{
  config = mkIf (cfg.enable && cfg.homepage.enable) {
    brew.homelab.forwardAuth.homepage = {
      host = "home.${cfg.domain}";
      displayName = "Homepage";
    };

    services.nginx.virtualHosts."home.${cfg.domain}" = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
      locations."/".proxyPass =
        "http://127.0.0.1:${toString config.services.homepage-dashboard.listenPort}";
    };

    services.homepage-dashboard = {
      enable = true;
      listenPort = 8082;
      allowedHosts = "home.${cfg.domain}";

      settings = {
        title = cfg.domain;
        theme = "dark";
        # The Dracula custom CSS overrides the variables of the gray preset.
        color = "gray";
        headerStyle = "clean";
        hideVersion = true;
        statusStyle = "dot";
      };

      widgets = [
        {
          resources = {
            cpu = true;
            memory = true;
            disk = [ "/persist" ];
            uptime = true;
          };
        }
      ]
      ++ optional cfg.searx.enable {
        search = {
          provider = "custom";
          url = "https://search.${cfg.domain}/search?q=";
          suggestionUrl = "https://search.${cfg.domain}/autocompleter?q=";
          showSearchSuggestions = true;
          target = "_self";
        };
      };

      services = filter (group: any (entries: entries != [ ]) (attrValues group)) [
        { Media = mediaGroup; }
        { Home = homeGroup; }
        { Tools = toolsGroup; }
        { Automation = automationGroup; }
        { Security = securityGroup; }
        { System = systemGroup; }
      ];

      customCSS = builtins.readFile ./homepage-dracula.css;

      environmentFiles =
        optional cfg.crowdsec.enable "/run/homepage-crowdsec.env"
        ++ optional cfg.home-assistant.enable vars.homepage_home_assistant.files.environment.path;
    };

    # Home Assistant only issues API tokens from a signed-in user's
    # profile page, so this one is pasted in. It carries that user's full
    # rights.
    clan.core.vars.generators.homepage_home_assistant = mkIf cfg.home-assistant.enable {
      files.environment = { };
      prompts.token = {
        description = "Long-lived access token from the Security tab of a Home Assistant user profile, for the homepage tile";
        type = "hidden";
      };
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        printf 'HOMEPAGE_VAR_HOME_ASSISTANT_TOKEN=%s\n' "$(cat "$prompts"/token)" > "$out"/environment
      '';
    };

    # Homepage reads secrets only through {{HOMEPAGE_VAR_*}} environment
    # substitution, so the machine credentials cscli writes to lapi.yaml
    # have to reach it as an environment file.
    systemd.services.homepage-crowdsec-credentials = mkIf cfg.crowdsec.enable {
      description = "Derive homepage crowdsec widget credentials from lapi.yaml";
      after = [ "crowdsec.service" ];
      before = [ "homepage-dashboard.service" ];
      wantedBy = [ "homepage-dashboard.service" ];
      serviceConfig.Type = "oneshot";
      path = [ pkgs.gnused ];
      script = ''
        set -euo pipefail
        umask 077
        credentials=/var/lib/crowdsec/lapi.yaml
        login=$(sed -n 's/^login: //p' "$credentials")
        password=$(sed -n 's/^password: //p' "$credentials")
        if [ -z "$login" ] || [ -z "$password" ]; then
          echo "no machine credentials found in $credentials" >&2
          exit 1
        fi
        printf 'HOMEPAGE_VAR_CROWDSEC_LOGIN=%s\nHOMEPAGE_VAR_CROWDSEC_PASSWORD=%s\n' \
          "$login" "$password" > /run/homepage-crowdsec.env
      '';
    };
  };
}
