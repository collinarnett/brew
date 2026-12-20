{
  inputs,
  self,
  ...
}:
{
  imports = [ inputs.terranix.flakeModule ];

  flake.modules.nixos.infra =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib)
        genAttrs
        getExe
        mapAttrs'
        mapAttrsToList
        mkEnableOption
        mkIf
        mkMerge
        mkOption
        nameValuePair
        types
        ;
      cfg = config.brew.infra;
      machineName = config.clan.core.settings.machine.name;
      generators = config.clan.core.vars.generators;

      # Roles Anywhere accepts an end-entity certificate only if it is
      # X.509v3, not a CA, signed with SHA-256 or stronger, and carries the
      # digitalSignature key usage.
      identityCertificate =
        name:
        let
          commonName = "${machineName}-${name}";
        in
        {
          dependencies = [ "infra-aws-ca" ];
          files."cert.pem".secret = false;
          files."key.pem" = { };
          validation = {
            inherit commonName;
            period = cfg.certificatePeriod;
          };
          runtimeInputs = [ pkgs.openssl ];
          script = ''
            openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 \
              -out "$out"/key.pem
            openssl req -new -key "$out"/key.pem -subj "/CN=${commonName}" \
              -out request.csr
            printf '%s\n' \
              'basicConstraints = critical, CA:FALSE' \
              'keyUsage = critical, digitalSignature' \
              'extendedKeyUsage = clientAuth' \
              'subjectKeyIdentifier = hash' \
              'authorityKeyIdentifier = keyid' \
              > extensions.cnf
            openssl x509 -req -in request.csr \
              -CA "$in"/infra-aws-ca/ca.crt -CAkey "$in"/infra-aws-ca/ca.key \
              -set_serial "0x$(openssl rand -hex 16)" -days 396 -sha256 \
              -extfile extensions.cnf -out "$out"/cert.pem
          '';
        };
    in
    {
      options.brew.infra = {
        enable = mkEnableOption ''
          the shared vars the infra OpenTofu configuration reads: the state
          passphrase and the Roles Anywhere CA. They are generated on the
          operator's machine and never deployed, so any one machine can
          declare them
        '';

        awsIdentities = mkOption {
          default = { };
          type = types.attrsOf (
            types.submodule (
              { name, ... }:
              let
                rolesAnywhere = generators.infra-aws-roles-anywhere.files;
                # Runs inside one of the identity's services, which systemd
                # hands the certificate and key as credentials.
                signer = pkgs.writeShellApplication {
                  name = "aws-${name}-credentials";
                  runtimeInputs = [ pkgs.aws-signing-helper ];
                  text = ''
                    exec aws_signing_helper credential-process \
                      --certificate "$CREDENTIALS_DIRECTORY/aws-certificate" \
                      --private-key "$CREDENTIALS_DIRECTORY/aws-private-key" \
                      --trust-anchor-arn ${rolesAnywhere.trust-anchor-arn.value} \
                      --profile-arn ${rolesAnywhere.profile-arn.value} \
                      --role-arn arn:aws:iam::${rolesAnywhere.account-id.value}:role/${machineName}-${name}
                  '';
                };
              in
              {
                options = {
                  policyStatements = mkOption {
                    type = types.nonEmptyListOf (types.attrsOf types.anything);
                    description = "IAM policy statements granted to the role this identity assumes.";
                  };

                  services = mkOption {
                    type = types.listOf types.str;
                    default = [ ];
                    example = [ "r53-ddns" ];
                    description = ''
                      Systemd services that authenticate as this identity.
                      Each receives the certificate and private key through
                      LoadCredential, and gets bash on its PATH because the AWS
                      SDKs run credential_process through `sh -c`.
                    '';
                  };

                  credentialsFile = mkOption {
                    type = types.path;
                    readOnly = true;
                    description = ''
                      AWS shared credentials file whose default profile
                      obtains this identity's role session from Roles
                      Anywhere. Point AWS_SHARED_CREDENTIALS_FILE at it.
                    '';
                    default = (pkgs.formats.ini { }).generate "aws-${name}-credentials" {
                      default.credential_process = getExe signer;
                    };
                  };
                };
              }
            )
          );
          description = ''
            AWS identities this machine holds through IAM Roles Anywhere.
            Each gets a client certificate with the subject
            `<machine>-<name>`, and the infra configuration creates a role of
            the same name that only that subject can assume.
          '';
        };

        certificatePeriod = mkOption {
          type = types.str;
          example = "2027";
          description = ''
            Issuance period of this machine's Roles Anywhere certificates,
            which are valid for 396 days. Changing it reissues every one of
            them on the next `clan vars generate`. Roles Anywhere emails a
            warning 45 days before a certificate expires.
          '';
        };
      };

      config = mkMerge [
        (mkIf cfg.enable {
          # OpenTofu derives the state encryption key from this passphrase.
          # Losing it makes infra/terraform.tfstate unreadable.
          clan.core.vars.generators.infra-state = {
            share = true;
            files.passphrase.deploy = false;
            runtimeInputs = [ pkgs.openssl ];
            script = ''
              openssl rand -base64 48 > "$out"/passphrase
            '';
          };

          # The trust anchor for every Roles Anywhere identity. Replacing
          # it reissues no certificates by itself; each identity has to be
          # regenerated against the new key.
          clan.core.vars.generators.infra-aws-ca = {
            share = true;
            files."ca.key".deploy = false;
            files."ca.crt".secret = false;
            runtimeInputs = [ pkgs.openssl ];
            script = ''
              openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 \
                -out "$out"/ca.key
              openssl req -x509 -new -key "$out"/ca.key -sha256 -days 3650 \
                -subj "/CN=brew Roles Anywhere CA" \
                -addext "basicConstraints = critical, CA:TRUE, pathlen:0" \
                -addext "keyUsage = critical, keyCertSign, cRLSign" \
                -addext "subjectKeyIdentifier = hash" \
                -out "$out"/ca.crt
            '';
          };

          # Roles Anywhere assigns these when the infra configuration
          # creates the trust anchor and profile; its apply writes them here
          # with `clan vars set`.
          clan.core.vars.generators.infra-aws-roles-anywhere = {
            share = true;
            files.account-id.secret = false;
            files.trust-anchor-arn.secret = false;
            files.profile-arn.secret = false;
            script = ''
              echo "infra-aws-roles-anywhere is written by \`nix run .#infra-apply\`, not generated." >&2
              exit 1
            '';
          };
        })

        (mkIf (cfg.awsIdentities != { }) {
          assertions = [
            {
              assertion = cfg.enable;
              message = "brew.infra.awsIdentities needs brew.infra.enable on the same machine, which declares the CA that signs them.";
            }
          ];
          clan.core.vars.generators = mapAttrs' (
            name: _: nameValuePair "infra-aws-${name}" (identityCertificate name)
          ) cfg.awsIdentities;

          systemd.services = mkMerge (
            mapAttrsToList (
              name: identity:
              genAttrs identity.services (_: {
                path = [ pkgs.bash ];
                serviceConfig.LoadCredential = [
                  "aws-certificate:${generators."infra-aws-${name}".files."cert.pem".path}"
                  "aws-private-key:${generators."infra-aws-${name}".files."key.pem".path}"
                ];
              })
            ) cfg.awsIdentities
          );
        })
      ];
    };

  perSystem =
    {
      config,
      inputs',
      lib,
      pkgs,
      ...
    }:
    let
      operatorMachine =
        let
          declaring = lib.attrNames (
            lib.filterAttrs (_: machine: machine.config.brew.infra.enable) self.nixosConfigurations
          );
        in
        if declaring == [ ] then
          throw "No machine sets brew.infra.enable, so the infra state passphrase has no generator."
        else
          lib.head declaring;

      # The external key provider protocol: a header line, the stored
      # metadata on stdin (null when only encrypting), then the key. The
      # passphrase feeds PBKDF2, which salts each write.
      stateKeyProvider = pkgs.writeShellApplication {
        name = "infra-state-key";
        runtimeInputs = [
          inputs'.clan-core.packages.default
          pkgs.coreutils
          pkgs.jq
        ];
        text = ''
          echo '{"magic":"OpenTofu-External-Key-Provider","version":1}'
          input=$(cat)
          key=$(clan vars get ${operatorMachine} infra-state/passphrase | base64 --wrap=0)
          if [ "$input" = null ]; then
            jq --null-input --arg key "$key" \
              '{keys: {encryption_key: $key}, meta: {external_data: {}}}'
          else
            jq --null-input --arg key "$key" \
              '{keys: {encryption_key: $key, decryption_key: $key}, meta: {external_data: {}}}'
          fi
        '';
      };

      # Writes the identifiers Roles Anywhere assigned into the shared vars
      # each machine builds its AWS credentials file from.
      rolesAnywhereVarsWriter = pkgs.writeShellApplication {
        name = "infra-roles-anywhere-vars";
        runtimeInputs = [ inputs'.clan-core.packages.default ];
        text = ''
          printf '%s' "$ACCOUNT_ID" |
            clan vars set ${operatorMachine} infra-aws-roles-anywhere/account-id
          printf '%s' "$TRUST_ANCHOR_ARN" |
            clan vars set ${operatorMachine} infra-aws-roles-anywhere/trust-anchor-arn
          printf '%s' "$PROFILE_ARN" |
            clan vars set ${operatorMachine} infra-aws-roles-anywhere/profile-arn
        '';
      };
    in
    {
      terranix.terranixConfigurations.infra = {
        workdir = "infra";
        terraformWrapper.package = pkgs.opentofu.withPlugins (p: [ p.hashicorp_aws ]);
        modules = [
          (import ./_opentofu.nix { inherit stateKeyProvider; })
          (import ./_dns.nix { inherit (self) nixosConfigurations; })
          ./_dmvnix-org.nix
          (import ./_roles-anywhere.nix {
            inherit (self) nixosConfigurations;
            inherit rolesAnywhereVarsWriter;
          })
        ];
      };

      # terranix's default package and devshell run `tofu apply` directly.
      # Here infra-plan saves an encrypted plan to infra/tfplan, and
      # infra-apply applies that saved plan and nothing else, then deletes it.
      terranix.exportPackages = false;
      terranix.exportDevShells = false;
      apps =
        let
          inherit (config.terranix.terranixConfigurations.infra.result) scripts;
        in
        {
          infra-plan.program = lib.getExe (
            pkgs.writeShellApplication {
              name = "infra-plan";
              runtimeInputs = [ scripts.plan ];
              text = ''plan -out=tfplan "$@"'';
            }
          );
          infra-apply.program = lib.getExe (
            pkgs.writeShellApplication {
              name = "infra-apply";
              runtimeInputs = [ scripts.apply ];
              text = ''
                apply tfplan
                rm infra/tfplan
              '';
            }
          );
        };
    };
}
