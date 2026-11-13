{
  # Point sops-nix at the persist path directly so the age key is available
  # during initrd activation (before impermanence bind mounts are set up).
  clan.core.vars.sops.secretUploadDirectory = "/persist/var/lib/sops-nix";

  environment.persistence."/persist" = {
    directories = [
      "/etc/NetworkManager/system-connections"
      "/var/cache/restic-backups-data"
      "/var/cache/restic-backups-state"
      "/var/lib/NetworkManager"
      "/var/lib/nixos"
      "/var/lib/sops-nix"
      "/var/lib/systemd/coredump"
      "/var/log"
      # Pulled models. Re-downloadable, so outside the backed-up save tier.
      {
        directory = "/var/lib/ollama";
        user = "ollama";
        group = "ollama";
        mode = "0700";
      }
    ];
    users.collin.directories = [
      # Downloaded card art, re-fetched on demand.
      ".cache/forge"
    ];
  };
  users.groups.multimedia = { };
  environment.persistence."/persist/save" = {
    users.collin = {
      directories = [
        ".config/pulse"
        ".config/Signal"
        ".local/share/Anki2"
        ".local/share/direnv"
        ".local/share/Steam"
        ".config/obs-studio"
        ".mozilla"
        "Documents"
        "Downloads"
        "Pictures"
        "Videos"
        "brew"
        "newt"
        "misc"
        "org"
        "projects"
        "work_projects"
        ".claude"
        # Forge decks, preferences, and quest and adventure saves.
        ".forge"
        ".radicle"
        {
          directory = ".gnupg";
          mode = "0700";
        }
        {
          directory = "keys";
          mode = "0700";
        }
        {
          directory = ".config/sops/age/";
          mode = "0700";
        }
        {
          directory = ".ssh";
          mode = "0700";
        }
      ];
      files = [
        ".zsh_history"
      ];
    };
  };
}
