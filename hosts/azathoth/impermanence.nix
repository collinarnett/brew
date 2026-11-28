{ config, ... }:
{
  # Point sops-nix at the persist path directly so the age key is available
  # during initrd activation (before impermanence bind mounts are set up).
  clan.core.vars.sops.secretUploadDirectory = "/persist/var/lib/sops-nix";

  environment.persistence."/persist" = {
    directories = [
      "/var/cache/restic-backups-data"
      "/var/cache/restic-backups-state"
      "/var/lib/sops-nix"
      "/var/log"
      "/var/lib/libvirt"
      "/var/lib/nixos"
      # Persist the whole dir (not just coredump) so systemd's
      # credential.secret survives reboots. Without it, anything created
      # via systemd-creds encrypt (libvirt's secrets-encryption-key, etc.)
      # becomes undecryptable after the next boot. Persisting as a file
      # via symlink doesn't work — systemd opens credential.secret with
      # O_NOFOLLOW and a symlink triggers ELOOP.
      "/var/lib/systemd"
      {
        directory = "/var/lib/jellyfin";
        user = "jellyfin";
        group = "jellyfin";
        mode = "0700";
      }
      {
        directory = "/var/lib/kavita";
        user = "kavita";
        group = "kavita";
        mode = "0700";
      }
      {
        directory = "/var/lib/kanidm";
        user = "kanidm";
        group = "kanidm";
        mode = "0700";
      }
      {
        directory = "/var/lib/acme";
        user = "acme";
        group = "acme";
        mode = "0755";
      }
      {
        directory = "/var/lib/grocy";
        user = "grocy";
        group = "nginx";
        mode = "0700";
      }
      # rqbit session state and downloads. Reconstructible (re-downloadable),
      # so it lives here rather than the backed-up /persist/save tier.
      {
        directory = "/var/lib/rqbit";
        user = "rqbit";
        group = "multimedia";
        mode = "0750";
      }
      # Seeded repositories are replicas of working copies that live in the
      # backed-up /persist/save tier, so the seed store is reconstructible.
      # If radicle issues/patches become the source of truth for a project,
      # move this to /persist/save and add a restic backup.
      {
        directory = "/var/lib/radicle";
        user = "radicle";
        group = "radicle";
        mode = "0750";
      }
      {
        directory = "/var/lib/mysql";
        user = "mysql";
        group = "mysql";
        mode = "0700";
      }
      {
        directory = "/var/lib/postgresql";
        user = "postgres";
        group = "postgres";
        mode = "0700";
      }
      # Hub state, the alert/decision database, and the LAPI/CAPI
      # credentials cscli writes at first start. Losing this would
      # re-register the machine and drop ban history.
      {
        directory = "/var/lib/crowdsec";
        user = "crowdsec";
        group = "crowdsec";
        mode = "0750";
      }
      # The firewall bouncer's LAPI key, issued once at registration. The
      # engine's database (also persisted) lists the bouncer after first
      # registration, so losing this key would leave the bouncer unable
      # to authenticate.
      {
        directory = "/var/lib/crowdsec-firewall-bouncer-register";
        user = "crowdsec";
        group = "crowdsec";
        mode = "0755";
      }
    ];
    files = [
      "/etc/nix/netrc"
    ];
    users.collin = {
      directories = [
        # Decrypted disc copies toe backup writes, and the only thing that
        # reads a drive at length. Tens of gigabytes each and re-creatable
        # from the disc, so they belong here rather than in the backed-up
        # /persist/save tier: a rip spanning a reboot still finds its copy,
        # and restic never carries them to S3.
        ".cache/toenail"
        # Downloaded card art, re-fetched on demand.
        ".cache/forge"
        # Proton Bridge's account vault, its keychain and the decrypted mail
        # it caches. Bridge re-downloads mail after a login, and this tier
        # keeps plaintext mail out of restic.
        {
          directory = ".config/protonmail";
          mode = "0700";
        }
        {
          directory = ".local/share/protonmail";
          mode = "0700";
        }
        # proton-cal's session tokens and derived key passphrase; a fresh
        # proton-cal login recreates them.
        {
          directory = ".config/proton-cal";
          mode = "0700";
        }
        # signal-cli's linked-device keys and account state. Relinking
        # recreates them, and this tier keeps them out of restic.
        {
          directory = ".local/share/signal-cli";
          mode = "0700";
        }
      ];
    };
  };
  users.groups.multimedia = { };
  environment.persistence."/persist/save" = {
    directories = [
      # Monica's uploads and the nightly MySQL dumps restic ships off-site.
      {
        directory = "/var/lib/monica";
        user = "monica";
        group = "monica";
        mode = "0750";
      }
      {
        directory = config.services.mysqlBackup.location;
        user = config.services.mysqlBackup.user;
        group = config.users.users.${config.services.mysqlBackup.user}.group;
        mode = "0700";
      }
      # OpenProject attachments and its secret key base, which signs
      # sessions and encrypts stored tokens.
      {
        directory = "/var/lib/openproject";
        user = "openproject";
        group = "openproject";
        mode = "0750";
      }
      # SparkyFitness uploads and the nightly PostgreSQL dumps restic ships
      # off-site.
      {
        directory = config.services.sparkyfitness.stateDir;
        user = config.services.sparkyfitness.user;
        group = config.services.sparkyfitness.group;
        mode = "0750";
      }
      {
        directory = config.services.postgresqlBackup.location;
        user = "postgres";
        group = "postgres";
        mode = "0700";
      }
      # Home Assistant's users, registries, automations and dashboards
      # exist nowhere else.
      {
        directory = config.services.home-assistant.configDir;
        user = "hass";
        group = "hass";
        mode = "0700";
      }
      # Zigbee2MQTT's table of paired devices and its coordinator backup.
      # Without them every device has to be paired again.
      {
        directory = config.services.zigbee2mqtt.dataDir;
        user = "zigbee2mqtt";
        group = "zigbee2mqtt";
        mode = "0700";
      }
      {
        directory = "/media";
        group = "multimedia";
        mode = "0770";
      }
      # Kanidm's nightly online backups: the live database in /persist is
      # rebuildable from these, and credentials/passkey enrollments are
      # irreplaceable, so the dumps belong in the restic-backed tier.
      {
        directory = "/var/lib/kanidm/backups";
        user = "kanidm";
        group = "kanidm";
        mode = "0700";
      }
    ];
    files = [
      "/root/.ssh/remotebuild"
      "/root/.ssh/remotebuild.pub"
    ];
    users.collin = {
      directories = [
        ".config/Signal"
        # The Signal message history signal-mcp records. signal-cli keeps
        # none, so nothing can rebuild it.
        {
          directory = ".local/share/signal-mcp";
          mode = "0700";
        }
        ".local/share/Anki2"
        ".local/share/direnv"
        ".local/share/zsh"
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
        ".codex"
        ".crawl"
        # Forge decks, preferences, and quest and adventure saves.
        ".forge"
        # MakeMKV registration key and settings.
        ".MakeMKV"
        ".radicle"
        ".config/obs-studio"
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
    };
  };
}
