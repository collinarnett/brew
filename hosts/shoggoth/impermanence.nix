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
      # Bluetooth pairings, so the controller reconnects after a reboot.
      "/var/lib/bluetooth"
    ];
    files = [ "/etc/machine-id" ];
  };

  environment.persistence."/persist/save" = {
    users.collin = {
      directories = [
        # Kodi settings and add-on data, including the Jellyfin login and
        # Moonlight's pairing, game list and box art.
        {
          directory = ".kodi";
          mode = "0700";
        }
        # Firefox profile, with the Netflix and Crunchyroll logins. Firefox
        # creates new profiles under XDG_CONFIG_HOME unless ~/.mozilla/firefox
        # already exists.
        ".config/mozilla"
      ];
    };
  };
}
