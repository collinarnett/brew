{ inputs, ... }:
{
  flake.modules.nixos.homelab =
    {
      config,
      lib,
      ...
    }:
    let
      inherit (lib)
        mkIf
        mkEnableOption
        mkOption
        types
        ;
      cfg = config.brew.homelab;
    in
    {
      imports = [
        "${inputs.nixpkgs-openproject}/nixos/modules/services/web-apps/openproject.nix"
        inputs.sparkyfitness.nixosModules.sparkyfitness
        ./_crowdsec.nix
        ./_grocy.nix
        ./_home-assistant.nix
        ./_homepage.nix
        ./_jellyfin.nix
        ./_kanidm.nix
        ./_kavita.nix
        ./_monica.nix
        ./_nginx.nix
        ./_oauth2-proxy.nix
        ./_openproject.nix
        ./_radicle.nix
        ./_rqbit.nix
        ./_searx.nix
        ./_sparkyfitness.nix
        ./_zigbee.nix
      ];

      options.brew.homelab = {
        enable = mkEnableOption "homelab";
        domain = mkOption {
          type = types.str;
          example = "example.com";
          description = ''
            Domain the services are published under. Each one takes a
            subdomain of it, and the certificates follow.
          '';
        };
        crowdsec = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "crowdsec";
            };
          };
        };
        grocy = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "grocy";
            };
          };
        };
        home-assistant = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "home-assistant";
            };
          };
        };
        zigbee = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "zigbee2mqtt and its mqtt broker";
              coordinatorInterface = mkOption {
                type = types.str;
                example = "eno1";
                description = ''
                  Ethernet interface cabled directly to the Zigbee
                  coordinator. It becomes a private point-to-point
                  link and stops being a DHCP client.
                '';
              };
              deviceNames = mkOption {
                type = types.attrsOf types.str;
                default = { };
                example = {
                  "0x00124b0000000001" = "Hallway Lamp";
                };
                description = ''
                  Names for paired devices, keyed by the IEEE address
                  Zigbee2MQTT shows for each one. A device without an
                  entry keeps whatever name the frontend gave it.
                '';
              };
            };
          };
        };
        homepage = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "homepage";
            };
          };
        };
        jellyfin = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "jellyfin";
            };
          };
        };
        kanidm = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "kanidm";
            };
          };
        };
        kavita = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "kavita";
            };
          };
        };
        radicle = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "radicle";
              follow = mkOption {
                type = types.listOf types.str;
                default = [ ];
                example = [ "did:key:z6MkjE3BSJn4Y129rhqi5rViSUru8KSBcCQdQcDZq1cnjumw" ];
                description = ''
                  DIDs to follow. The seed accepts and periodically
                  auto-seeds every repository these identities publish.
                '';
              };
              seedRepositories = mkOption {
                type = types.listOf types.str;
                default = [ ];
                example = [ "rad:z3gqcJUoA1n9HaHKufZs5FCSGazv5" ];
                description = ''
                  Repository IDs to seed unconditionally and pin in the
                  web UI.
                '';
              };
            };
          };
        };
        rqbit = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "rqbit";
            };
          };
        };
        searx = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "searx";
            };
          };
        };
        sparkyfitness = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "sparkyfitness";
            };
          };
        };
        monica = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "monica";
            };
          };
        };
        openproject = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "openproject";
            };
          };
        };
        nginx = mkOption {
          default = { };
          type = types.submodule {
            options = {
              enable = mkEnableOption "nginx";
            };
          };
        };
      };

      config = mkIf cfg.enable {
        users.groups.multimedia = { };
        systemd.tmpfiles.rules = [
          "d /media 0770 - multimedia - -"
        ];

        # Credentials for the DNS-01 challenge, shared by every vhost
        # certificate and by kanidm's. The IAM user behind them may only
        # write _acme-challenge TXT records in the zone below, so a leak
        # cannot redirect a hostname or reach the rest of the account.
        clan.core.vars.generators.acme-aws-credentials = {
          files.acme-aws-credentials = {
            group = "acme";
            mode = "0440";
          };
          prompts.acme-aws-credentials = {
            description = "AWS credentials file contents for the ACME route53 challenge";
            type = "multiline";
            persist = true;
          };
        };

        # lego's route53 provider finds the zone by name, reads the record
        # set, writes the challenge and waits on the change. Writes are
        # limited to _acme-challenge TXT records under this domain, so the
        # role cannot redirect a hostname.
        brew.infra.awsIdentities.acme.owner = "acme";
        # The nixpkgs acme module runs lego for each certificate in
        # acme-order-renew-<cert>.service.
        brew.infra.awsIdentities.acme.services = map (cert: "acme-order-renew-${cert}") (
          lib.attrNames (lib.filterAttrs (_: cert: cert.dnsProvider == "route53") config.security.acme.certs)
        );
        brew.infra.awsIdentities.acme.policyStatements = [
          {
            Effect = "Allow";
            Action = "route53:ListHostedZonesByName";
            Resource = "*";
          }
          {
            Effect = "Allow";
            Action = "route53:GetChange";
            Resource = "arn:aws:route53:::change/*";
          }
          {
            Effect = "Allow";
            Action = "route53:ListResourceRecordSets";
            Resource = "arn:aws:route53:::hostedzone/*";
          }
          {
            Effect = "Allow";
            Action = "route53:ChangeResourceRecordSets";
            Resource = "arn:aws:route53:::hostedzone/*";
            Condition = {
              "ForAllValues:StringLike"."route53:ChangeResourceRecordSetsNormalizedRecordNames" = [
                "_acme-challenge.${cfg.domain}"
                "_acme-challenge.*.${cfg.domain}"
              ];
              "ForAllValues:StringEquals"."route53:ChangeResourceRecordSetsRecordTypes" = [ "TXT" ];
            };
          }
        ];
      };
    };
}
