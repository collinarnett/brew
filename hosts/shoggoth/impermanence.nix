{
  # Point sops-nix at the persist path directly so the age key is available
  # during initrd activation (before impermanence bind mounts are set up).
  clan.core.vars.sops.secretUploadDirectory = "/persist/var/lib/sops-nix";

  environment.persistence."/persist" = {
    directories = [
      "/etc/NetworkManager/system-connections"
      "/var/lib/NetworkManager"
      "/var/lib/nixos"
      "/var/lib/sops-nix"
      "/var/log"
    ];
    files = [ "/etc/machine-id" ];
  };

  environment.persistence."/persist/save" = {
    users.collin = {
      directories = [
        # Jellyfin server login, Kodi settings, and the favourites launchers.
        {
          directory = ".kodi";
          mode = "0700";
        }
        # Firefox profile — the Netflix and Crunchyroll logins live here.
        ".mozilla"
        # Moonlight's client certificate and its pairing with vampire.
        ".config/Moonlight Game Streaming Project"
      ];
    };
  };
}
