{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
  host = "zigbee.${cfg.domain}";
  z2m = config.services.zigbee2mqtt;
  vars = config.clan.core.vars.generators;
  yaml = pkgs.formats.yaml { };

  # A /30 holds exactly the two ends of the cable.
  link = {
    host = "10.106.38.1";
    coordinator = "10.106.38.2";
    prefixLength = 30;
  };

  broker = {
    address = "127.0.0.1";
    port = 1883;
  };

  # Zigbee2MQTT namespaces its own topics under base_topic and announces
  # entities to Home Assistant under the discovery prefix.
  topicAcl = [
    "readwrite ${z2m.settings.mqtt.base_topic}/#"
    "readwrite homeassistant/#"
  ];
in
{
  config = mkIf (cfg.enable && cfg.zigbee.enable) {
    assertions = [
      {
        assertion = cfg.kanidm.enable && cfg.nginx.enable;
        message = "brew.homelab.zigbee publishes the Zigbee2MQTT frontend through nginx behind the homelab's kanidm sign-in.";
      }
    ];

    # The coordinator is a network device with an unauthenticated web UI
    # and an unauthenticated socket to the radio, so it gets a cable of
    # its own instead of a place on the LAN. It asks for an address over
    # DHCP out of the box; a pool of one address makes the lease it gets
    # a constant, with nothing configured on the device.
    systemd.network.networks."30-zigbee-coordinator" = {
      matchConfig.Name = cfg.zigbee.coordinatorInterface;
      address = [ "${link.host}/${toString link.prefixLength}" ];
      networkConfig.DHCPServer = true;
      dhcpServerConfig = {
        PoolOffset = 2;
        PoolSize = 1;
        # No gateway and no resolver: the coordinator has nothing to
        # reach beyond this host.
        EmitRouter = false;
        EmitDNS = false;
      };
      linkConfig.RequiredForOnline = "no";
    };
    networking.firewall.interfaces.${cfg.zigbee.coordinatorInterface}.allowedUDPPorts = [ 67 ];

    # Docker and libvirt forward and masquerade for their guests, which
    # would carry any container or VM on this host through to the
    # coordinator. Nothing may be routed across the link in either
    # direction. The mangle table is traversed before the filter rules
    # those two daemons insert, and neither of them touches it.
    networking.firewall.extraCommands = ''
      iptables -t mangle -D FORWARD -o ${cfg.zigbee.coordinatorInterface} -j DROP 2>/dev/null || true
      iptables -t mangle -D FORWARD -i ${cfg.zigbee.coordinatorInterface} -j DROP 2>/dev/null || true
      iptables -t mangle -A FORWARD -o ${cfg.zigbee.coordinatorInterface} -j DROP
      iptables -t mangle -A FORWARD -i ${cfg.zigbee.coordinatorInterface} -j DROP
    '';
    networking.firewall.extraStopCommands = ''
      iptables -t mangle -D FORWARD -o ${cfg.zigbee.coordinatorInterface} -j DROP 2>/dev/null || true
      iptables -t mangle -D FORWARD -i ${cfg.zigbee.coordinatorInterface} -j DROP 2>/dev/null || true
    '';

    # Zigbee2MQTT rewrites configuration.yaml from the Nix store on every
    # start, so a network identity it generated itself would be replaced
    # on the next restart and strand every paired device. The identity
    # is generated here once instead. The key is the only secret part;
    # both PAN IDs are broadcast in every beacon.
    clan.core.vars.generators.zigbee2mqtt = {
      files."secret.yaml".owner = "zigbee2mqtt";
      files.mqtt_password = { };
      files.pan_id.secret = false;
      files.ext_pan_id.secret = false;
      runtimeInputs = with pkgs; [
        coreutils
        gnused
      ];
      script = ''
        random_bytes() {
          od -An -vtu1 -N"$1" /dev/urandom | tr -s ' \n' ' ' | sed 's/^ //; s/ $//; s/ /, /g'
        }
        head -c 32 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/mqtt_password
        {
          printf 'network_key: [%s]\n' "$(random_bytes 16)"
          printf "mqtt_password: '%s'\n" "$(cat "$out"/mqtt_password)"
        } > "$out"/secret.yaml
        shuf -i 1-65534 -n 1 > "$out"/pan_id
        printf '[%s]\n' "$(random_bytes 8)" > "$out"/ext_pan_id
      '';
    };

    clan.core.vars.generators.home_assistant_mqtt_password = mkIf cfg.home-assistant.enable {
      files.home_assistant_mqtt_password = { };
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 32 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/home_assistant_mqtt_password
      '';
    };

    services.mosquitto = {
      enable = true;
      listeners = [
        {
          inherit (broker) address port;
          users = {
            zigbee2mqtt = {
              passwordFile = vars.zigbee2mqtt.files.mqtt_password.path;
              acl = topicAcl;
            };
          }
          // lib.optionalAttrs cfg.home-assistant.enable {
            # Home Assistant takes its broker connection only from the
            # MQTT integration's setup dialog, which wants this
            # listener's address and port, this user name, and the
            # output of `clan vars get <machine>
            # home_assistant_mqtt_password/home_assistant_mqtt_password`.
            home-assistant = {
              passwordFile = vars.home_assistant_mqtt_password.files.home_assistant_mqtt_password.path;
              acl = topicAcl;
            };
          };
        }
      ];
    };

    services.zigbee2mqtt = {
      enable = true;
      settings = {
        # The settings schema this file is written against. Without it
        # Zigbee2MQTT migrates the file from schema 1 on every start.
        version = 5;
        homeassistant.enabled = cfg.home-assistant.enable;
        # Zigbee2MQTT merges these files in order and writes only to the
        # first, leaving out every device a later file names. Newly
        # paired devices land in devices.yaml in the data directory, and
        # the names declared here override it.
        devices = [
          "devices.yaml"
          (yaml.generate "zigbee2mqtt-device-names.yaml" (
            lib.mapAttrs (_: name: { friendly_name = name; }) cfg.zigbee.deviceNames
          ))
        ];
        mqtt = {
          server = "mqtt://${broker.address}:${toString broker.port}";
          user = "zigbee2mqtt";
          password = "!${vars.zigbee2mqtt.files."secret.yaml".path} mqtt_password";
        };
        serial = {
          port = "tcp://${link.coordinator}:6638";
          # The SLZB-06U's radio is a CC2652P running Z-Stack.
          adapter = "zstack";
        };
        advanced = {
          # Changing any of these four forms a new network, and every
          # device has to be paired again. Channel 25 sits above Wi-Fi
          # channel 11, clear of the 1/6/11 grid.
          channel = 25;
          network_key = "!${vars.zigbee2mqtt.files."secret.yaml".path} network_key";
          pan_id = builtins.fromJSON vars.zigbee2mqtt.files.pan_id.value;
          ext_pan_id = builtins.fromJSON vars.zigbee2mqtt.files.ext_pan_id.value;
          log_output = [ "console" ];
        };
        frontend = {
          enabled = true;
          host = "127.0.0.1";
          # 8080 is taken by searx.
          port = 8100;
          url = "https://${host}";
        };
      };
    };

    systemd.services.zigbee2mqtt = {
      after = [ "mosquitto.service" ];
      wants = [ "mosquitto.service" ];
    };

    # The frontend has no accounts of its own and can pair, rename and
    # remove devices.
    brew.homelab.forwardAuth.zigbee = {
      inherit host;
      displayName = "Zigbee2MQTT";
    };

    services.nginx.virtualHosts.${host} = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://${z2m.settings.frontend.host}:${toString z2m.settings.frontend.port}";
        proxyWebsockets = true;
      };
    };
  };
}
