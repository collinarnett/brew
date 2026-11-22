{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;
  kodiKey = config.clan.core.vars.generators.jellyfin-kodi.files.api_key;

  # Jellyfin has no declarative API keys; it checks every request's token
  # against the ApiKeys table. Registering the shared key before Jellyfin
  # opens its database keeps the write out of a running server, and dropping
  # any other "Kodi" key makes regenerating the var a rotation.
  registerKodiKey = pkgs.writeShellApplication {
    name = "jellyfin-register-kodi-key";
    runtimeInputs = with pkgs; [
      sqlite
      util-linux
    ];
    text = ''
      db=/var/lib/jellyfin/data/jellyfin.db
      token=$(< ${kodiKey.path})
      if [[ ! $token =~ ^[0-9a-f]{32}$ ]]; then
        echo "${kodiKey.path} does not hold a 32-character hex Jellyfin token" >&2
        exit 1
      fi
      if [[ ! -f $db ]]; then
        echo "$db does not exist yet; the Kodi key is registered on the next start" >&2
        exit 0
      fi
      # As the jellyfin user, so any journal files SQLite creates stay
      # writable by the server.
      runuser -u jellyfin -- sqlite3 "$db" <<SQL
      DELETE FROM ApiKeys WHERE Name = 'Kodi' AND AccessToken != '$token';
      INSERT INTO ApiKeys (AccessToken, DateCreated, DateLastActivity, Name)
        SELECT '$token', datetime('now'), datetime('now'), 'Kodi'
        WHERE NOT EXISTS (SELECT 1 FROM ApiKeys WHERE AccessToken = '$token');
      SQL
    '';
  };
in
{
  config = mkIf (cfg.enable && cfg.jellyfin.enable) {
    services.jellyfin.enable = true;
    users.users.jellyfin.extraGroups = [ "multimedia" ];

    clan.core.vars.generators.jellyfin-kodi = import ./_jellyfin-kodi-key.nix { inherit pkgs; };
    systemd.services.jellyfin.serviceConfig.ExecStartPre = [ "+${lib.getExe registerKodiKey}" ];

    # Auth handled inside Jellyfin by jellyfin-plugin-sso (OIDC against
    # Kanidm). Every Jellyfin user is pinned to AuthenticationProviderId =
    # Jellyfin.Plugin.SSO_Auth.Api.SSOController, so password login is dead
    # even with the form publicly exposed. Native clients (Finamp audio
    # streams, /socket websocket) need the proxy out of the way.
    services.nginx.virtualHosts."media.${cfg.domain}" = {
      enableACME = true;
      # DNS-01 through the acme defaults; HTTP-01 cannot reach this host.
      acmeRoot = null;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:8096";
        proxyWebsockets = true;
      };
    };
  };
}
