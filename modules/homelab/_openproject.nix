{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
  host = "projects.${cfg.domain}";
  issuer = "https://idm.${cfg.domain}/oauth2/openid/openproject";
  vars = config.clan.core.vars.generators.openproject;
in
{
  config = mkIf (cfg.enable && cfg.openproject.enable) {
    assertions = [
      {
        assertion = cfg.kanidm.enable;
        message = "brew.homelab.openproject signs in through the homelab's kanidm.";
      }
    ];

    # OpenProject reads the OIDC client secret from its environment. The
    # secret is also a file of its own, which the kanidm provisioner reads to
    # register the client. The local admin account keeps a password login for
    # when kanidm is down; without one set here it would be seeded as
    # admin/admin for whoever signs in first.
    clan.core.vars.generators.openproject = {
      files.oidc_client_secret.owner = "kanidm";
      files.env = { };
      files.admin_password = { };
      runtimeInputs = with pkgs; [
        coreutils
        openssl
      ];
      script = ''
        openssl rand -base64 48 | tr -d '+/=\n' > "$out"/oidc_client_secret
        printf 'OPENPROJECT_OPENID__CONNECT_KANIDM_SECRET=%s\n' "$(cat "$out"/oidc_client_secret)" > "$out"/env
        openssl rand -base64 32 | tr -d '+/=\n' > "$out"/admin_password
      '';
    };

    services.openproject = {
      enable = true;
      environmentFiles = [ vars.files.env.path ];
      initialAdminPasswordFile = vars.files.admin_password.path;
      settings = {
        OPENPROJECT_HOST__NAME = host;
        # The seeder creates the provider on first start and updates it on
        # every later one, so these settings stay the source of truth.
        OPENPROJECT_OPENID__CONNECT_KANIDM_DISPLAY__NAME = "Kanidm";
        OPENPROJECT_OPENID__CONNECT_KANIDM_IDENTIFIER = "openproject";
        OPENPROJECT_OPENID__CONNECT_KANIDM_ISSUER = issuer;
        OPENPROJECT_OPENID__CONNECT_KANIDM_AUTHORIZATION__ENDPOINT = "https://idm.${cfg.domain}/ui/oauth2";
        OPENPROJECT_OPENID__CONNECT_KANIDM_TOKEN__ENDPOINT = "https://idm.${cfg.domain}/oauth2/token";
        OPENPROJECT_OPENID__CONNECT_KANIDM_USERINFO__ENDPOINT = "${issuer}/userinfo";
        OPENPROJECT_OPENID__CONNECT_KANIDM_JWKS__URI = "${issuer}/public_key.jwk";
        OPENPROJECT_OPENID__CONNECT_KANIDM_ATTRIBUTE__MAP_LOGIN = "preferred_username";
        # Matched against the claim kanidm's claim map emits; members gain
        # and lose the OpenProject admin flag at each sign-in.
        OPENPROJECT_OPENID__CONNECT_KANIDM_ATTRIBUTE__MAP_ADMIN = "openproject_admin";
        # Kanidm users arrive through OIDC; nobody signs up with a password.
        OPENPROJECT_SELF__REGISTRATION = 0;
      };
    };

    services.nginx.virtualHosts.${host} = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
    };

    # Work packages cannot be recreated, so a nightly dump lands in the
    # backed-up tier ahead of the restic job that ships it.
    services.postgresqlBackup = {
      enable = true;
      databases = [ config.services.openproject.database.name ];
    };
  };
}
