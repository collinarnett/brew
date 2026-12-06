{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  cfg = config.brew.homelab;

  # Records library changes while Kodi clients are offline; Jellyfin for
  # Kodi reads it at startup to pick up what it missed. Built for Jellyfin's
  # 12.0 plugin ABI, from the official plugin repository.
  kodiSyncQueue = pkgs.fetchzip {
    url = "https://repo.jellyfin.org/files/plugin/kodi-sync-queue/kodi-sync-queue_16.0.0.0.zip";
    hash = "sha256-9C+y1GVQBnnYChP+B8bC/XKzM7ZXkLIq9OWa6qBXjo4=";
    stripRoot = false;
  };
in
{
  config = mkIf (cfg.enable && cfg.jellyfin.enable) {
    services.jellyfin.enable = true;
    users.users.jellyfin.extraGroups = [ "multimedia" ];

    # Jellyfin loads a plugin from its own directory under plugins/ and
    # rewrites that directory's meta.json at startup, failing to start at all
    # if it cannot. The copy is made by the service itself, as jellyfin, so
    # the plugin's files are writable by it. Plugins load at startup only.
    systemd.services.jellyfin = {
      preStart = ''
        plugin=${lib.escapeShellArg "${config.services.jellyfin.dataDir}/plugins/KodiSyncQueue_16.0.0.0"}
        if [ ! -e "$plugin" ]; then
          ${pkgs.coreutils}/bin/cp -r --no-preserve=mode ${kodiSyncQueue} "$plugin"
        fi
      '';
      restartTriggers = [ kodiSyncQueue ];
    };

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
