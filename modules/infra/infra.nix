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
      inherit (lib) mkIf mkEnableOption;
      cfg = config.brew.infra;
    in
    {
      options.brew.infra.enable = mkEnableOption ''
        the shared vars the infra OpenTofu configuration reads. They are
        generated on the operator's machine and never deployed, so any one
        machine can declare them
      '';

      config = mkIf cfg.enable {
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
      };
    };

  perSystem =
    {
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
    in
    {
      terranix.terranixConfigurations.infra = {
        workdir = "infra";
        terraformWrapper.package = pkgs.opentofu.withPlugins (p: [ p.hashicorp_aws ]);
        modules = [
          (import ./_opentofu.nix { inherit stateKeyProvider; })
          (import ./_dns.nix { inherit (self) nixosConfigurations; })
          ./_dmvnix-org.nix
        ];
      };
    };
}
