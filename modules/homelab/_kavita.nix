{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
in
{
  config = mkIf (cfg.enable && cfg.kavita.enable) {
    clan.core.vars.generators.kavita_token_key = {
      files.kavita_token_key.owner = "kavita";
      runtimeInputs = [ pkgs.coreutils ];
      # Kavita requires a JWT signing key of at least 512 bits.
      script = ''
        head -c 64 /dev/urandom | base64 --wrap=0 > "$out"/kavita_token_key
      '';
    };

    clan.core.vars.generators.kavita_oidc_client_secret = mkIf cfg.kanidm.enable {
      files.kavita_oidc_client_secret = { };
      runtimeInputs = [ pkgs.coreutils ];
      script = ''
        head -c 48 /dev/urandom | base64 --wrap=0 | tr -d '+/=' > "$out"/kavita_oidc_client_secret
      '';
    };

    services.nginx.virtualHosts."books.${cfg.domain}" = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
      # The books name resolves only to the yggdrasil address. The lan name
      # has an A record for this host's home-network address, for e-readers
      # that cannot join the mesh.
      serverAliases = [ "books.lan.${cfg.domain}" ];
      locations."/" = {
        proxyPass = "http://${config.services.kavita.settings.IpAddresses}:${toString config.services.kavita.settings.Port}";
        proxyWebsockets = true;
      };
    };

    services.kavita = {
      enable = true;
      # Each key replaces the matching @key@ placeholder in appsettings.json
      # at service start; TokenKey's default is "@token_key@".
      credentials = {
        token_key = config.clan.core.vars.generators.kavita_token_key.files.kavita_token_key.path;
      }
      // lib.optionalAttrs cfg.kanidm.enable {
        oidc_secret =
          config.clan.core.vars.generators.kavita_oidc_client_secret.files.kavita_oidc_client_secret.path;
      };
      settings = {
        IpAddresses = "127.0.0.1";
        # 5000 is taken by the docker registry.
        Port = 5001;
        # Kavita copies only Authority, ClientId, Secret and CustomScopes from
        # this file into its database on each start. Every other OIDC option
        # exists only in kavita.db and is set under Settings → Server → OpenID
        # Connect:
        #   Provision Accounts, Sync User Settings: on
        #   Roles Claim "groups", Roles Prefix "kavita-" (the kanidm claim map
        #     emits "kavita-Admin")
        #   Auto Login, Disable Password Authentication: on. The latter also
        #     blocks admins; API-key login is the remaining way in if OIDC
        #     breaks.
        # The first-run admin account links to its kanidm identity by email.
        OpenIdConnectSettings = mkIf cfg.kanidm.enable {
          Authority = "https://idm.${cfg.domain}/oauth2/openid/kavita";
          ClientId = "kavita";
          Secret = "@oidc_secret@";
        };
      };
    };

    users.users.kavita.extraGroups = [ "multimedia" ];
  };
}
