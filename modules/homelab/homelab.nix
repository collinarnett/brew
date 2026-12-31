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
        apps = mkOption {
          internal = true;
          default = { };
          description = ''
            Applications people can be given access to. Each service
            registers itself here, and kanidm gets a group per role.
          '';
          type = types.attrsOf (
            types.submodule (
              { name, config, ... }:
              let
                # Kanidm group names are conventionally snake_case.
                stem = lib.replaceStrings [ "-" ] [ "_" ] name;
              in
              {
                options = {
                  roles = mkOption {
                    type = types.listOf (
                      types.enum [
                        "user"
                        "admin"
                      ]
                    );
                    default = [ "user" ];
                    description = "Roles the application distinguishes.";
                  };
                  userGroup = mkOption {
                    type = types.str;
                    readOnly = true;
                    default = "${stem}_users";
                    description = "Kanidm group whose members may sign in.";
                  };
                  adminGroup = mkOption {
                    type = types.str;
                    readOnly = true;
                    default = "${stem}_admins";
                    description = "Kanidm group whose members administer the application.";
                  };
                  groupsFor = mkOption {
                    type = types.functionTo (types.listOf types.str);
                    readOnly = true;
                    default = role: [ config.userGroup ] ++ lib.optional (role == "admin") config.adminGroup;
                    description = "Kanidm groups a person holding the given role belongs to.";
                  };
                };
              }
            )
          );
        };
        users = mkOption {
          default = { };
          example = lib.literalExpression ''
            {
              alice = {
                displayName = "Alice";
                mailAddress = "alice@example.com";
                access = {
                  jellyfin = "user";
                  kavita = "admin";
                };
              };
            }
          '';
          description = ''
            People with a kanidm account, keyed by username, and the
            applications each may use. An application left out of
            `access` refuses the person at kanidm's sign-in.

            The value ends up world-readable in the Nix store. Where the
            configuration is public, set it from a private module.

            A new person has no credentials; `kanidm person credential
            create-reset-token <username>` prints the link where they enrol
            a passkey or password.
          '';
          type = types.attrsOf (
            types.submodule ({
              options = {
                displayName = mkOption {
                  type = types.str;
                  example = "Alice";
                  description = "Name shown in kanidm and the applications.";
                };
                mailAddress = mkOption {
                  type = types.str;
                  example = "alice@example.com";
                  description = ''
                    The person's mail address. Kavita, OpenProject,
                    SparkyFitness and Monica key their account on it.
                  '';
                };
                access = mkOption {
                  default = { };
                  description = "Role the person holds in each application.";
                  type = types.submodule {
                    options = lib.mapAttrs (
                      app: appCfg:
                      mkOption {
                        type = types.nullOr (types.enum appCfg.roles);
                        default = null;
                        description = "Role in ${app}; null for no access.";
                      }
                    ) cfg.apps;
                  };
                };
              };
            })
          );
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
              libraries = mkOption {
                # Kanidm accepts no other characters in a claim value.
                type = types.listOf (types.strMatching "[0-9a-zA-Z_]+([:-][0-9a-zA-Z_]+)*");
                example = [ "Books" ];
                description = ''
                  Libraries people with the user role can read, named
                  exactly as Kavita shows them. Kavita gives a person no
                  library that kanidm does not name, and kanidm cannot
                  name one with a space in it.
                '';
              };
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

        # lego's route53 provider finds the zone by name, reads the record
        # set, writes the challenge and waits on the change. Writes are
        # limited to _acme-challenge TXT records under this domain, so the
        # role cannot redirect a hostname.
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
